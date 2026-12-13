package online.attomarket.atta

import android.content.Context
import android.graphics.Color
import android.view.Gravity
import android.view.View
import android.widget.*
import com.yandex.mobile.ads.common.AdBindingResult
import com.yandex.mobile.ads.common.AdRequest
import com.yandex.mobile.ads.common.AdRequestError
import com.yandex.mobile.ads.nativeads.*
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

class NativeCards(private val ctx: Context, messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    private val pending = mutableMapOf<String, NativeAdLoader>()
    private val ready = mutableMapOf<String, Card>()

    init {
        MethodChannel(messenger, "atta/native").setMethodCallHandler { call, result ->
            val key = call.argument<String>("key") ?: return@setMethodCallHandler result.success(false)
            when (call.method) {
                "release" -> {
                    pending.remove(key)?.cancelLoading()
                    ready.remove(key)
                    result.success(null)
                }
                "prepare" -> {
                    if (pending.size + ready.size >= 2) return@setMethodCallHandler result.success(false)
                    val unit = call.argument<String>("unit") ?: return@setMethodCallHandler result.success(false)
                    val debug = ctx.applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE != 0
                    if (!(debug && unit == "demo-native-content-yandex") &&
                        !Regex("R-M-[0-9]{1,15}-[0-9]{1,12}").matches(unit)) return@setMethodCallHandler result.success(false)
                    val loader = NativeAdLoader(ctx)
                    pending[key] = loader
                    loader.loadAd(AdRequest.Builder(unit).build(),
                        object : NativeAdLoadListener {
                            override fun onAdFailedToLoad(error: AdRequestError) {
                                pending.remove(key)
                                result.success(false)
                            }
                            override fun onAdLoaded(nativeAd: NativeAd) {
                                if (pending.remove(key) == null) return result.success(false)
                                val card = runCatching {
                                    Card(ctx, nativeAd, call.argument<Boolean>("dark") == true,
                                        call.argument<Int>("width")!!, call.argument<Int>("height")!!)
                                }.getOrNull()
                                if (card != null) ready[key] = card
                                result.success(card != null)
                            }
                        })
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        ready.remove(args as? String ?: "") ?: object : PlatformView {
            // A route can close while Flutter is scheduling view creation.
            private val detached = View(context)
            override fun getView(): View = detached
            override fun dispose() = Unit
        }

    private class Card(ctx: Context, private val ad: NativeAd, dark: Boolean, w: Int, h: Int) : PlatformView {
        private val root = NativeAdView(ctx)
        override fun getView(): View = root
        override fun dispose() { root.removeAllViews() }

        init {
            val a = ad.adAssets
            require(a.media?.hasVideo != true && a.rating == null && a.warning == null &&
                    !a.callToAction.isNullOrBlank() && !a.sponsored.isNullOrBlank())
            fun dp(n: Int) = (n * ctx.resources.displayMetrics.density).toInt()
            fun label(size: Float) = TextView(ctx).apply {
                textSize = size
                setTextColor(if (dark) Color.WHITE else Color.BLACK)
            }
            val column = LinearLayout(ctx).apply {
                orientation = LinearLayout.VERTICAL
                setPadding(dp(6),dp(4),dp(6),dp(4))
            }
            root.addView(column, -1, -1)
            val row = LinearLayout(ctx).apply { gravity = Gravity.CENTER_VERTICAL }
            val sponsored = label(12f)
            val age = label(12f)
            val feedback = ImageView(ctx)
            row.addView(sponsored, LinearLayout.LayoutParams(0,-2,1f))
            row.addView(age)
            row.addView(feedback,dp(32),dp(32))
            column.addView(row)
            val media = MediaView(ctx)
            column.addView(media, LinearLayout.LayoutParams(-1,0,1f))
            val title = label(14f)
            val body = label(12f)
            val domain = label(12f)
            val price = label(12f)
            val reviews = label(12f)
            val icon = ImageView(ctx)
            val favicon = ImageView(ctx)
            val identity = LinearLayout(ctx)
            if (a.icon != null) identity.addView(icon, dp(24),dp(24))
            if (a.favicon != null) identity.addView(favicon,dp(20),dp(20))
            identity.addView(domain)
            val action = label(14f).apply {
                gravity = Gravity.CENTER
                setBackgroundColor(Color.rgb(15,86,215))
                setTextColor(Color.WHITE)
                minHeight = dp(36)
            }
            listOf(title,body,identity,price,reviews,action).forEach { column.addView(it) }
            val binder = NativeAdViewBinder.Builder(root)
                .setSponsoredView(sponsored).setAgeView(age).setFeedbackView(feedback)
                .setMediaView(media).setTitleView(title).setBodyView(body).setDomainView(domain)
                .setPriceView(price).setReviewCountView(reviews).setCallToActionView(action)
            if (a.icon != null) binder.setIconView(icon)
            if (a.favicon != null) binder.setFaviconView(favicon)
            require(ad.bindNativeAd(binder.build()) is AdBindingResult.Success)
            listOf(body,domain,price,reviews).filter { it.text.isNullOrEmpty() }.forEach { it.visibility = View.GONE }
            fun exact(n: Int) = View.MeasureSpec.makeMeasureSpec(dp(n), View.MeasureSpec.EXACTLY)
            root.measure(exact(w),exact(h))
            require(media.measuredHeight >= dp(72) && row.measuredWidth <= dp(w-12))
        }
    }
}
