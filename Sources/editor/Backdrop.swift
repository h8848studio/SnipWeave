import AppKit
import SwiftUI

struct Backdrop: Equatable, Codable {
  var style = 0
  var padding = 48.0
  var radius = 20.0
  var shadow = true
  static let names = ["background.original", "background.bay", "background.sunset", "background.lilac", "background.graphite", "background.paper", "background.clear"]
  static let pairs = [
    (0, 0), (0x08365F, 0x4AE1C5), (0xCA4677, 0xFFCA7A), (0x4841A8, 0xD3B5FF), (0x18202C, 0x536878),
    (0xF8F9FC, 0xF8F9FC), (0, 0),
  ]
  static func color(_ n: Int) -> CGColor {
    CGColor(
      srgbRed: CGFloat(n >> 16) / 255, green: CGFloat((n >> 8) & 255) / 255,
      blue: CGFloat(n & 255) / 255, alpha: 1)
  }
  static var stored: Self {
    guard let d = UserDefaults.standard.data(forKey: "backdrop"),
      let b = try? JSONDecoder().decode(Self.self, from: d), names.indices.contains(b.style),
      (0...128).contains(b.padding), (0...64).contains(b.radius)
    else { return Self() }
    return b
  }
  func draw(_ image: CGImage, preview: Bool = false, stitched: Bool = false) -> CGImage? {
    if style == 0 && !preview { return image }
    let pad = style == 0 ? 0 : Int(padding)
    let w = image.width + pad * 2
    let h = image.height + pad * 2
    let k = preview ? min(1, min(920 / CGFloat(w), 600 / CGFloat(h))) : 1
    let width = max(1, Int((CGFloat(w) * k).rounded()))
    let height = max(1, Int((CGFloat(h) * k).rounded()))
    // Budget captured pixels before the optional border (at most 128 px per side).
    let longImage = stitched && (0...128).contains(pad)
      && Join.fits(width: image.width, height: image.height)
    guard width * height <= 64_000_000 || longImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
      let c = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    c.scaleBy(x: CGFloat(width) / CGFloat(w), y: CGFloat(height) / CGFloat(h))
    let content = CGRect(x: pad, y: pad, width: image.width, height: image.height)
    let r = style == 0 ? 0 : min(CGFloat(radius), min(content.width, content.height) / 2)
    let path = CGPath(roundedRect: content, cornerWidth: r, cornerHeight: r, transform: nil)
    if style > 0 {
      let pair = Self.pairs[style]
      let gradient = style == 6 ? nil : CGGradient(colorsSpace: space,
        colors: [Self.color(pair.0), Self.color(pair.1)] as CFArray, locations: nil)
      let castsShadow = shadow && pad > 0
      // Quartz dithers gradients relative to the clip. Keep non-uniform
      // gradients in one pass, otherwise their color rounding can change.
      let solid = pair.0 == pair.1
      if !solid, let gradient {
        c.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: w, y: h), options: [])
      }
      func drawBackground() {
        if solid, let gradient {
          c.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: w, y: h), options: [])
        }
        guard castsShadow else { return }
        c.saveGState()
        c.setShadow(
          offset: CGSize(width: 0, height: -min(9, CGFloat(pad) / 5)),
          blur: min(36, CGFloat(pad) * 0.63), color: CGColor(gray: 0, alpha: 0.33))
        c.addPath(path)
        c.setFillColor(CGColor(gray: 0, alpha: 1))
        c.fillPath()
        c.restoreGState()
      }

      // Only the rim needs a blur: the opaque caster fills the interior
      // black even under transparent pixels. Disjoint integer clips prevent
      // double blending, without changing the shadow path or its radius.
      let inner = content.insetBy(dx: ceil(r) + 1, dy: ceil(r) + 1)
      if stitched && !preview && castsShadow && content.height > 4096 && inner.width > 0 {
        c.setFillColor(gray: 0, alpha: 1)
        c.fill(inner)
        let bands = [
          CGRect(x: 0, y: 0, width: CGFloat(w), height: inner.minY),
          CGRect(x: 0, y: inner.maxY, width: CGFloat(w), height: inner.minY),
          CGRect(x: 0, y: inner.minY, width: inner.minX, height: inner.height),
          CGRect(x: inner.maxX, y: inner.minY, width: inner.minX, height: inner.height)
        ]
        for band in bands {
          c.saveGState()
          c.clip(to: band)
          drawBackground()
          c.restoreGState()
        }
      } else {
        drawBackground()
      }
    }
    c.addPath(path)
    c.clip()
    c.interpolationQuality = preview ? .medium : .none
    c.draw(image, in: content)
    return c.makeImage()
  }
}

struct BackdropPicker: View {
  @Binding var value: Backdrop
  let image: CGImage
  var body: some View {
    VStack(spacing: 14) {
      ZStack {
        RoundedRectangle(cornerRadius: 12).fill(Color.secondary.opacity(0.09))
        if let result = value.draw(image, preview: true) {
          Image(decorative: result, scale: 1).resizable().scaledToFit().padding(10)
        }
      }.frame(height: 200)
      Picker(L("tool.background"), selection: $value.style) {
        ForEach(Backdrop.names.indices, id: \.self) { i in Text(L(Backdrop.names[i])).tag(i) }
      }.pickerStyle(.segmented).labelsHidden()
      HStack(spacing: 12) {
        Text(L("background.padding"))
        Slider(value: $value.padding, in: 0...128, step: 4)
        Text("\(Int(value.padding)) px").monospacedDigit().frame(width: 54)
        Text(L("background.radius"))
        Slider(value: $value.radius, in: 0...64, step: 2)
        Text("\(Int(value.radius)) px").monospacedDigit().frame(width: 48)
        Toggle(L("background.shadow"), isOn: $value.shadow)
      }.disabled(value.style == 0)
    }
  }
}

struct Decorator: View {
  @State var value: Backdrop
  let image: CGImage
  let finish: (Backdrop?) -> Void
  var body: some View {
    ZStack {
      Color.black.opacity(0.34).contentShape(Rectangle()).onTapGesture { finish(nil) }
      VStack(alignment: .leading, spacing: 18) {
        Text(L("settings.background")).font(.title2.bold())
        BackdropPicker(value: $value, image: image)
        HStack {
          Text(L("background.once")).foregroundStyle(.secondary)
          Spacer()
          Button(L("tool.cancel")) { finish(nil) }.keyboardShortcut(.cancelAction)
          Button(L("common.apply")) { finish(value) }.keyboardShortcut(.defaultAction)
        }
      }.padding(24).frame(width: 570).background(
        .regularMaterial, in: RoundedRectangle(cornerRadius: 18))
    }.frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
extension Canvas {
  func openBackdrop() {
    guard let host = window?.contentView, let im = render() else { return }
    let overlay = NSView(frame: host.bounds)
    let ui = Decorator(value: decoration, image: im) { [weak self, weak overlay] result in
      if let self {
        if let result {
          self.decoration = result
          self.updateButtons()
        }
        self.window?.makeFirstResponder(self)
      }
      overlay?.removeFromSuperview()
    }
    let content = NSHostingView(rootView: ui)
    content.frame = overlay.bounds
    content.autoresizingMask = [.width, .height]
    overlay.addSubview(content)
    host.addSubview(overlay)
    window?.makeFirstResponder(content)
  }
  func outputImage() -> CGImage? {
    guard let im = render() else { return nil }
    guard let result = autoreleasepool(invoking: { decoration.draw(im, stitched: stitched) }) else {
      NSSound.beep()
      return nil
    }
    return result
  }
}
