import Flutter
import UIKit
import YandexMobileAds

@MainActor
final class NativeCards: NSObject, @preconcurrency FlutterPlatformViewFactory {
  private var pending = [String: NativeAdLoader]()
  private var ready = [String: Card]()
  private let channel: FlutterMethodChannel

  init(_ messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "atta/native", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, let args = call.arguments as? [String: Any],
            let key = args["key"] as? String else { return result(false) }
      if call.method == "device" {
        var system = utsname()
        uname(&system)
        let model = withUnsafeBytes(of: &system.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return result("\(model) · iOS \(UIDevice.current.systemVersion)")
      }
      if call.method == "previewSummary" {
        if let summary = args["summary"] as? String, summary.utf8.count < 4096,
           let cache = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
          try? summary.write(to: cache.appendingPathComponent("atta-preview-50.txt"),
                             atomically: true, encoding: .utf8)
        }
        return result(nil)
      }
      if call.method == "release" {
        self.pending[key] = nil
        self.ready[key] = nil
        return result(nil)
      }
      guard call.method == "prepare",
            let width = args["width"] as? NSNumber, let height = args["height"] as? NSNumber
      else { return result(false) }
      guard let unit = args["unit"] as? String else { return result(false) }
      var allowed = unit.range(of: "^R-M-[0-9]{1,15}-[0-9]{1,12}$", options: .regularExpression) != nil
      #if DEBUG
      allowed = allowed || unit == "demo-native-content-yandex"
      #endif
      #if DEBUG && targetEnvironment(simulator)
      let traceDemo = unit == "demo-native-content-yandex"
      if traceDemo { NSLog("ATTA native simulator: allowed=\(allowed)") }
      #endif
      guard allowed else { return result(false) }
      let diagnostics = args["diagnostics"] as? Bool == true || args["measure"] as? Bool == true
      let slot = args["slot"] as? String ?? "home"
      let report: (String) -> Void = { [weak self] value in
        if diagnostics {
          self?.channel.invokeMethod("nativeEvent", arguments: ["event": value, "slot": slot])
        }
      }
      guard self.ready.count + self.pending.count < 2 else {
        report("buffer full")
        return result(false)
      }
      let loader = NativeAdLoader()
      self.pending[key] = loader
      let request = AdRequest(adUnitID: unit)
      #if DEBUG && targetEnvironment(simulator)
      if traceDemo { NSLog("ATTA native simulator: starting SDK request") }
      #endif
      loader.loadAd(with: request, options: NativeAdOptions()) { [weak self] response in
        #if DEBUG && targetEnvironment(simulator)
        if traceDemo {
          switch response {
          case .success:
            NSLog("ATTA native simulator: SDK loaded a creative")
          case let .failure(error):
            let e = error as NSError
            NSLog("ATTA native simulator: SDK load error domain=\(e.domain) code=\(e.code)")
          }
        }
        #endif
        guard let self, self.pending.removeValue(forKey: key) != nil else {
          report("cancelled")
          return result(false)
        }
        guard case let .success(ad) = response else {
          if case let .failure(error) = response {
            let e = error as NSError
            if e.isYandexMobileAdsError && e.code == AdErrorCode.noFill.rawValue {
              report("SDK no fill")
            } else {
              report("SDK load failed (code \(e.code))")
            }
          }
          return result(false)
        }
        report("SDK creative loaded")
        let size = CGSize(width: width.doubleValue, height: height.doubleValue)
        let compact = args["compactLayout"] as? Bool == true
        var omitRating = compact
        #if DEBUG && targetEnvironment(simulator)
        omitRating = omitRating || traceDemo
        #endif
        let start = DispatchTime.now().uptimeNanoseconds
        let card = Card(ad, size: size, dark: args["dark"] as? Bool == true,
                        omitRating: omitRating, compact: compact, diagnostics: diagnostics, report: report)
        #if DEBUG && targetEnvironment(simulator)
        if traceDemo { NSLog("ATTA native simulator: ready=\(card != nil)") }
        #endif
        if diagnostics {
          let micros = (DispatchTime.now().uptimeNanoseconds - start) / 1000
          self.channel.invokeMethod("nativeCost", arguments: Int(micros))
        }
        self.ready[key] = card
        result(card != nil)
      }
    }
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    guard let key = args as? String else { return Card() }
    if let card = ready.removeValue(forKey: key) { return card }
    channel.invokeMethod("nativeUnavailable", arguments: key)
    return Card()
  }

  @MainActor private final class Card: NSObject, @preconcurrency FlutterPlatformView, NativeAdDelegate {
    private let root = NativeAdView()
    private var ad: NativeAd?
    private var reportEvent: ((String) -> Void)?
    func nativeAdDidClick(_ ad: any NativeAd) { reportEvent?("SDK click") }
    func nativeAd(_ ad: any NativeAd, didTrackImpression impressionData: (any ImpressionData)?) {
      reportEvent?("SDK impression")
    }
    func view() -> UIView { root }
    override init() { super.init() }

    init?(_ ad: NativeAd, size: CGSize, dark: Bool, omitRating: Bool,
          compact: Bool, diagnostics: Bool, report: @escaping (String) -> Void) {
      super.init()
      let assets = ad.adAssets()
      #if DEBUG && targetEnvironment(simulator)
      NSLog("ATTA native simulator: assets video=\(assets.media?.hasVideo == true) warning=\(assets.warning != nil) rating=\(assets.rating != nil) sponsored=\(assets.sponsored?.isEmpty == false) CTA=\(assets.callToAction?.isEmpty == false)")
      #endif
      let ratingAllowed = assets.rating == nil || omitRating
      guard assets.media?.hasVideo != true else { report("filtered: video"); return nil }
      guard ratingAllowed else { report("filtered: legacy rating rule"); return nil }
      guard assets.sponsored?.isEmpty == false, assets.callToAction?.isEmpty == false else {
        report("filtered: required marker or CTA missing")
        return nil
      }
      self.ad = ad
      if diagnostics {
        reportEvent = report
        ad.delegate = self
      }
      root.frame = CGRect(origin: .zero, size: size)
      root.overrideUserInterfaceStyle = dark ? .dark : .light
      let column = UIStackView(frame: compact ? root.bounds : root.bounds.insetBy(dx: 6, dy: 4))
      column.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      column.axis = .vertical
      root.addSubview(column)
      func label(_ size: CGFloat = 12) -> UILabel {
        let v = UILabel()
        v.numberOfLines = 0
        v.font = .systemFont(ofSize: size)
        v.setContentCompressionResistancePriority(.required, for: .vertical)
        return v
      }
      let mark = label(), age = label(), menu = UIButton(type: .custom)
      root.sponsoredLabel = mark
      root.ageLabel = age
      root.feedbackButton = menu
      menu.widthAnchor.constraint(equalToConstant: 32).isActive = true
      menu.heightAnchor.constraint(equalToConstant: 32).isActive = true
      let disclosure = UIStackView(arrangedSubviews: [mark, age, menu])
      if !compact { column.addArrangedSubview(disclosure) }
      let media = NativeMediaView()
      if compact { media.contentMode = .scaleAspectFit }
      root.mediaView = media
      column.addArrangedSubview(media)
      let details = compact ? UIStackView() : column
      if compact {
        details.axis = .vertical
        // The feed owns the screen safe area. A scrolling card must not
        // inherit the home indicator inset as it crosses the screen edge.
        for stack in [column, details, disclosure] {
          stack.insetsLayoutMarginsFromSafeArea = false
        }
        details.isLayoutMarginsRelativeArrangement = true
        details.layoutMargins = UIEdgeInsets(top: 0, left: 6, bottom: 4, right: 6)
        disclosure.alignment = .center
        mark.font = .systemFont(ofSize: 12, weight: .medium)
        details.addArrangedSubview(disclosure)
        column.addArrangedSubview(details)
        media.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        media.setContentHuggingPriority(UILayoutPriority(rawValue: 249), for: .vertical)
      }
      let title = label(14), body = label(), domain = label(), price = label(), reviews = label()
      root.titleLabel = title
      if !compact {
        root.bodyLabel = body
        root.reviewCountLabel = reviews
      }
      root.domainLabel = domain
      root.priceLabel = price
      let identity = UIStackView()
      for isIcon in [true, false] where
        (isIcon ? assets.icon : (compact ? nil : assets.favicon)) != nil {
        let image = UIImageView()
        image.contentMode = .scaleAspectFit
        image.widthAnchor.constraint(equalToConstant: 24).isActive = true
        image.heightAnchor.constraint(equalToConstant: 24).isActive = true
        identity.addArrangedSubview(image)
        if isIcon { root.iconImageView = image } else { root.faviconImageView = image }
      }
      identity.addArrangedSubview(domain)
      let action = UIButton(type: .custom)
      action.backgroundColor = UIColor(red: 0.06, green: 0.34, blue: 0.84, alpha: 1)
      action.titleLabel?.font = .systemFont(ofSize: 14)
      action.heightAnchor.constraint(equalToConstant: 36).isActive = true
      root.callToActionButton = action
      if compact {
        action.layer.cornerRadius = 9
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        [title, identity, price, action].forEach { details.addArrangedSubview($0) }
      } else {
        [title, body, identity, price, reviews, action].forEach { column.addArrangedSubview($0) }
      }
      if assets.warning != nil {
        let warning = label()
        root.warningLabel = warning
        details.addArrangedSubview(warning)
      }
      do { try ad.bind(with: root) } catch {
        #if DEBUG && targetEnvironment(simulator)
        let e = error as NSError
        NSLog("ATTA native simulator: bind error domain=\(e.domain) code=\(e.code)")
        #endif
        let code = (error as NSError).code
        report("SDK bind failed (code \(code))")
        return nil
      }
      root.layoutIfNeeded()
      #if DEBUG && targetEnvironment(simulator)
      NSLog("ATTA native simulator: layout mediaHeight=\(media.bounds.height) CTAWidth=\(action.intrinsicContentSize.width) availableWidth=\(column.bounds.width)")
      #endif
      if compact {
        // Keep SDK image updates from resizing the stack after binding.
        let height = media.heightAnchor.constraint(equalToConstant: media.bounds.height)
        height.priority = UILayoutPriority(rawValue: 999)
        height.isActive = true
        action.titleLabel?.adjustsFontSizeToFitWidth = true
        action.titleLabel?.minimumScaleFactor = 0.85
      }
      guard media.bounds.height >= 72 else { report("layout: media too short"); return nil }
      guard action.intrinsicContentSize.width <= action.bounds.width else {
        report("layout: CTA too wide")
        return nil
      }
    }
  }
}
