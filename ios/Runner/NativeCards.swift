import Flutter
import UIKit
import YandexMobileAds

@MainActor
final class NativeCards: NSObject, @preconcurrency FlutterPlatformViewFactory {
  private var pending = [String: NativeAdLoader]()
  private var ready = [String: Card]()

  init(_ messenger: FlutterBinaryMessenger) {
    super.init()
    let channel = FlutterMethodChannel(name: "atta/native", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self, let args = call.arguments as? [String: Any],
            let key = args["key"] as? String else { return result(false) }
      if call.method == "release" {
        self.pending[key] = nil
        self.ready[key] = nil
        return result(nil)
      }
      guard call.method == "prepare", self.ready.count + self.pending.count < 2,
            let width = args["width"] as? NSNumber, let height = args["height"] as? NSNumber
      else { return result(false) }
      guard let unit = args["unit"] as? String else { return result(false) }
      var allowed = unit.range(of: "^R-M-[0-9]{1,15}-[0-9]{1,12}$", options: .regularExpression) != nil
      #if DEBUG
      allowed = allowed || unit == "demo-native-content-yandex"
      #endif
      guard allowed else { return result(false) }
      let loader = NativeAdLoader()
      self.pending[key] = loader
      let request = AdRequest(adUnitID: unit)
      loader.loadAd(with: request, options: NativeAdOptions()) { [weak self] response in
        guard let self, self.pending.removeValue(forKey: key) != nil,
              case let .success(ad) = response else { return result(false) }
        let size = CGSize(width: width.doubleValue, height: height.doubleValue)
        let card = Card(ad, size: size, dark: args["dark"] as? Bool == true)
        self.ready[key] = card
        result(card != nil)
      }
    }
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?) -> FlutterPlatformView {
    ready.removeValue(forKey: args as? String ?? "") ?? Card()
  }

  @MainActor private final class Card: NSObject, @preconcurrency FlutterPlatformView {
    private let root = NativeAdView()
    private var ad: NativeAd?
    func view() -> UIView { root }
    override init() { super.init() }

    init?(_ ad: NativeAd, size: CGSize, dark: Bool) {
      super.init()
      let assets = ad.adAssets()
      guard assets.media?.hasVideo != true, assets.warning == nil, assets.rating == nil,
            assets.sponsored?.isEmpty == false, assets.callToAction?.isEmpty == false else { return nil }
      self.ad = ad
      root.frame = CGRect(origin: .zero, size: size)
      root.overrideUserInterfaceStyle = dark ? .dark : .light
      let column = UIStackView(frame: root.bounds.insetBy(dx: 6, dy: 4))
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
      column.addArrangedSubview(UIStackView(arrangedSubviews: [mark, age, menu]))
      let media = NativeMediaView()
      root.mediaView = media
      column.addArrangedSubview(media)
      let title = label(14), body = label(), domain = label(), price = label(), reviews = label()
      root.titleLabel = title
      root.bodyLabel = body
      root.domainLabel = domain
      root.priceLabel = price
      root.reviewCountLabel = reviews
      let identity = UIStackView()
      for isIcon in [true, false] where (isIcon ? assets.icon : assets.favicon) != nil {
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
      [title, body, identity, price, reviews, action].forEach { column.addArrangedSubview($0) }
      do { try ad.bind(with: root) } catch { return nil }
      root.layoutIfNeeded()
      guard media.bounds.height >= 72, action.intrinsicContentSize.width <= column.bounds.width else { return nil }
    }
  }
}
