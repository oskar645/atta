package online.attomarket.atta

import android.content.Context
import android.graphics.Color
import android.util.Log
import android.graphics.drawable.GradientDrawable
import android.view.Gravity
import android.view.View
import android.widget.*
import com.yandex.mobile.ads.common.AdBindingResult
import com.yandex.mobile.ads.common.AdRequest
import com.yandex.mobile.ads.common.AdRequestError
import com.yandex.mobile.ads.common.ImpressionData
import com.yandex.mobile.ads.nativeads.*
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

class NativeCards(private val ctx: Context, messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    private companion object {
        val REAL_UNIT = Regex("R-M-[0-9]{1,15}-[0-9]{1,12}")
    }
    private val pending = mutableMapOf<String, NativeAdLoader>()
    private val ready = mutableMapOf<String, Card>()
    private val channel = MethodChannel(messenger, "atta/native")

    init {
        channel.setMethodCallHandler { call, result ->
            val key = call.argument<String>("key") ?: return@setMethodCallHandler result.success(false)
            when (call.method) {
                "device" -> result.success("${android.os.Build.MODEL} · Android ${android.os.Build.VERSION.RELEASE}")
                "release" -> {
                    pending.remove(key)?.cancelLoading()
                    ready.remove(key)
                    result.success(null)
                }
                "prepare" -> {
                    val unit = call.argument<String>("unit") ?: return@setMethodCallHandler result.success(false)
                    val diagnostics = call.argument<Boolean>("diagnostics") == true
                    val measure = call.argument<Boolean>("measure") == true
                    val slot = call.argument<String>("slot") ?: "home"
                    val report: (String) -> Unit = { message ->
                        if (measure) channel.invokeMethod("nativeEvent", mapOf("slot" to slot, "event" to message))
                        if (diagnostics) Log.i("ATTANativeAds", "ATTA native Android [$unit]: $message")
                    }
                    if (pending.size + ready.size >= 2) {
                        report("native buffer full")
                        return@setMethodCallHandler result.success(false)
                    }
                    val debug = ctx.applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE != 0
                    val real = REAL_UNIT.matches(unit)
                    if (!(debug && unit == "demo-native-content-yandex") && !real)
                        return@setMethodCallHandler result.success(false)
                    val compact = call.argument<Boolean>("compactLayout") == true
                    val loader = NativeAdLoader(ctx)
                    pending[key] = loader
                    report("SDK request started")
                    loader.loadAd(AdRequest.Builder(unit).build(),
                        object : NativeAdLoadListener {
                            override fun onAdFailedToLoad(error: AdRequestError) {
                                pending.remove(key)
                                report("SDK load failed (code ${error.code})")
                                result.success(false)
                            }
                            override fun onAdLoaded(nativeAd: NativeAd) {
                                if (pending.remove(key) == null) return result.success(false)
                                report("SDK creative loaded")
                                val start = System.nanoTime()
                                val card = runCatching {
                                    Card(ctx, nativeAd, call.argument<Boolean>("dark") == true,
                                        call.argument<Int>("width")!!, call.argument<Int>("height")!!, compact, report, diagnostics || measure)
                                }.onFailure { error ->
                                    report("card rejected: " + if (error is IllegalArgumentException) {
                                        error.message?.takeIf { it.startsWith("ATTA: ") } ?: "invalid layout"
                                    } else {
                                        error.javaClass.simpleName
                                    })
                                }.getOrNull()
                                if (measure) channel.invokeMethod("nativeCost", (System.nanoTime() - start) / 1000L)
                                if (card != null) ready[key] = card
                                result.success(card != null)
                            }
                        })
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        val key = args as? String
        val card = if (key == null) null else ready.remove(key)
        if (card != null) return card
        if (key != null) channel.invokeMethod("nativeUnavailable", key)
        return object : PlatformView {
            private val detached = View(context)
            override fun getView(): View = detached
            override fun dispose() = Unit
        }
    }

    private class Card(ctx: Context, private val ad: NativeAd, dark: Boolean, w: Int, h: Int, compact: Boolean,
                       report: (String) -> Unit, diagnostics: Boolean) : PlatformView {
        private val root = NativeAdView(ctx)
        override fun getView(): View = root
        override fun dispose() { root.removeAllViews() }

        init {
            val a = ad.adAssets
            require(a.media?.hasVideo != true) { "ATTA: filtered video" }
            require(a.rating == null || compact) { "ATTA: filtered legacy rating rule" }
            require(!a.callToAction.isNullOrBlank() && !a.sponsored.isNullOrBlank()) {
                "ATTA: required marker or CTA missing"
            }
            fun dp(n: Int) = (n * ctx.resources.displayMetrics.density).toInt()
            fun label(size: Float) = TextView(ctx).apply {
                textSize = size
                setTextColor(if (dark) Color.WHITE else Color.BLACK)
            }
            val column = LinearLayout(ctx).apply {
                orientation = LinearLayout.VERTICAL
                if (!compact) setPadding(dp(6),dp(4),dp(6),dp(4))
            }
            root.addView(column, -1, -1)
            val row = LinearLayout(ctx).apply { gravity = Gravity.CENTER_VERTICAL }
            val sponsored = label(12f)
            val age = label(12f)
            val feedback = ImageView(ctx)
            row.addView(sponsored, LinearLayout.LayoutParams(0,-2,1f))
            row.addView(age)
            row.addView(feedback,dp(32),dp(32))
            if (!compact) column.addView(row)
            val media = MediaView(ctx)
            column.addView(media, LinearLayout.LayoutParams(-1,0,1f))
            val details = if (compact) LinearLayout(ctx).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(6), 0, dp(6), dp(4))
                addView(row)
                column.addView(this, LinearLayout.LayoutParams(-1, -2))
            } else column
            val title = label(14f)
            if (compact) title.setTypeface(title.typeface, android.graphics.Typeface.BOLD)
            val body = label(12f)
            val domain = label(12f)
            val price = label(12f)
            val reviews = label(12f)
            val icon = ImageView(ctx).apply {
                if (compact) scaleType = ImageView.ScaleType.FIT_CENTER
            }
            val favicon = ImageView(ctx)
            val identity = LinearLayout(ctx)
            if (a.icon != null) identity.addView(icon, dp(24),dp(24))
            if (!compact && a.favicon != null) identity.addView(favicon,dp(20),dp(20))
            identity.addView(domain)
            val action = label(14f).apply {
                gravity = Gravity.CENTER
                if (compact) {
                    background = GradientDrawable().apply {
                        setColor(Color.rgb(15,86,215))
                        cornerRadius = dp(9).toFloat()
                    }
                } else {
                    setBackgroundColor(Color.rgb(15,86,215))
                }
                setTextColor(Color.WHITE)
                minHeight = dp(36)
            }
            val views = if (compact) listOf(title,identity,price,action)
                else listOf(title,body,identity,price,reviews,action)
            views.forEach { details.addView(it) }
            val binder = NativeAdViewBinder.Builder(root)
                .setSponsoredView(sponsored).setAgeView(age).setFeedbackView(feedback)
                .setMediaView(media).setTitleView(title).setDomainView(domain)
                .setPriceView(price).setCallToActionView(action)
            if (a.warning != null) {
                val warning = label(12f)
                details.addView(warning)
                binder.setWarningView(warning)
            }
            if (!compact) binder.setBodyView(body).setReviewCountView(reviews)
            if (a.icon != null) binder.setIconView(icon)
            if (!compact && a.favicon != null) binder.setFaviconView(favicon)
            require(ad.bindNativeAd(binder.build()) is AdBindingResult.Success) {
                "ATTA: SDK bind failed"
            }
            listOf(body,domain,price,reviews).filter { it.text.isNullOrEmpty() }.forEach { it.visibility = View.GONE }
            fun exact(n: Int) = View.MeasureSpec.makeMeasureSpec(dp(n), View.MeasureSpec.EXACTLY)
            root.measure(exact(w),exact(h))
            require(media.measuredHeight >= dp(72)) { "ATTA: media too short" }
            // Compare against the actual, individually rounded pixel padding.
            // dp(w - 12) can be one pixel narrower on fractional-density screens.
            val contentWidth = details.measuredWidth - details.paddingLeft - details.paddingRight
            require(contentWidth > 0 && row.measuredWidth <= contentWidth) { "ATTA: header too wide" }
            if (diagnostics) {
                ad.setNativeAdEventListener(object : NativeAdEventListener {
                    override fun onAdClicked() = Unit
                    override fun onImpression(impressionData: ImpressionData?) {
                        report("SDK impression")
                    }
                })
            }
        }
    }
}
