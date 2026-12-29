import SwiftUI

extension Color {
  init(rgb: Int) {
    self.init(
      red: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255,
      blue: Double(rgb & 255) / 255)
  }
  static func tone(_ light: Int, _ dark: Int) -> Color {
    Color(
      uiColor: UIColor { traits in
        UIColor(Color(rgb: traits.userInterfaceStyle == .dark ? dark : light))
      })
  }
  static let ink = tone(0x122F29, 0xEBFCF5)
  static let sub = tone(0x61736C, 0xA1B9B1)
  static let leaf = tone(0x00795F, 0x6BDCBD)
  static let onLeaf = tone(0xFFFFFF, 0x0C392F)
  static let pale = tone(0xE3F2EC, 0x1F443B)
  static let paper = tone(0xF4F6F2, 0x0C1916)
  static let tile = tone(0xFFFFFF, 0x152A24)
  static let fir = Color(rgb: 0x0C392F)
  static let sun = Color(rgb: 0xFF9858)
}

extension View {
  func panel(_ padding: CGFloat = 19) -> some View {
    self.padding(padding).frame(maxWidth: .infinity, alignment: .leading)
      .background(Color.tile, in: RoundedRectangle(cornerRadius: 26))
      .shadow(color: .black.opacity(0.043), radius: 12, y: 5)
  }
}

struct Brand: View {
  var body: some View {
    HStack(spacing: 7) {
      Canvas { ctx, s in
        ctx.scaleBy(x: s.width / 36, y: s.height / 30)
        var p = Path()
        p.move(to: .init(x: 2, y: 24))
        for (x, y) in [(14, 5), (21, 17), (26, 12), (34, 25)] { p.addLine(to: CGPoint(x: x, y: y)) }
        ctx.stroke(
          p, with: .color(Color.leaf), style: .init(lineWidth: 4, lineCap: .round, lineJoin: .round)
        )
        ctx.fill(Path(ellipseIn: CGRect(x: 23, y: 1, width: 7, height: 7)), with: .color(Color.sun))
        var trail = Path()
        trail.move(to: CGPoint(x: 13, y: 26))
        trail.addCurve(
          to: CGPoint(x: 19, y: 17), control1: CGPoint(x: 11, y: 20),
          control2: CGPoint(x: 18, y: 22))
        ctx.stroke(trail, with: .color(Color.leaf), style: .init(lineWidth: 2.5, lineCap: .round))
      }.frame(width: 33, height: 29)
      Text("RunTrace").font(.system(size: 26, weight: .heavy, design: .rounded)).tracking(-0.9)
    }.foregroundStyle(Color.ink)
  }
}

struct SpringButton: ButtonStyle {
  @Environment(\.accessibilityReduceMotion) var reduced
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.scaleEffect(configuration.isPressed && !reduced ? 0.965 : 1)
      .opacity(configuration.isPressed ? 0.82 : 1)
      .animation(
        reduced ? nil : .spring(duration: 0.3, bounce: 0.32), value: configuration.isPressed)
  }
}

private enum NightSky {
  static let stars: [CGRect] = {
    var result = [CGRect]()
    for index in 0..<38 {
      let column: Int = (index * 97) % 379
      let square: Int = index * index
      let seed: Int = square * 17 + index * 83 + 31
      let row: Int = seed % 71
      let size: CGFloat = CGFloat(index % 3) * 0.48 + 0.6
      let frame = CGRect(x: CGFloat(column), y: CGFloat(row), width: size, height: size)
      result.append(frame)
    }
    return result
  }()
}

struct SceneArt: View {
  @Environment(\.accessibilityReduceMotion) var reduced
  @Environment(\.colorScheme) var scheme
  var body: some View {
    let night = scheme == .dark
    TimelineView(.animation(minimumInterval: 1 / 18, paused: reduced)) { t in
      let phase = reduced ? 0.0 : sin(t.date.timeIntervalSinceReferenceDate * 0.33)
      Canvas { ctx, s in
        ctx.scaleBy(x: s.width / 380, y: s.height / 230)
        func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        func ink(_ rgb: Int) -> Color { Color(rgb: rgb) }
        func blob(_ frame: CGRect, _ color: Color) {
          ctx.fill(Path(ellipseIn: frame), with: .color(color))
        }
        let box = Path(CGRect(x: 0, y: 0, width: 380, height: 230))
        ctx.fill(
          box,
          with: .linearGradient(
            Gradient(
              colors: night
                ? [ink(0x10283B), ink(0x255074), ink(0x538EA2), ink(0xFF9769)]
                : [ink(0x307C79), ink(0xACCFBC), ink(0xFFCD86), ink(0xFFE7B3)]),
            startPoint: pt(105, 0), endPoint: pt(299, 134)))
        let sun = pt(295 + phase * 3, 51 + phase * 2)
        if night {
          for frame in NightSky.stars { blob(frame, .white.opacity(0.72)) }
        }
        ctx.fill(
          box,
          with: .radialGradient(
            .init(
              colors: night
                ? [ink(0xD8F5FF), ink(0x9CC5EB).opacity(0.24), .clear]
                : [ink(0xFFF5C9), ink(0xFFD490).opacity(0.52), .clear]), center: sun,
            startRadius: 4, endRadius: 124))
        blob(
          CGRect(x: sun.x - 23, y: sun.y - 23, width: 46, height: 46),
          ink(night ? 0xECF9FF : 0xFFF5CB))
        for i in 0...3 {
          let h = Double(i)
          blob(
            CGRect(x: 172 + h * 50 + phase * 10, y: 54 + h * 5, width: 65 + h * 14, height: 1.3),
            .white.opacity(0.17))
        }
        func range(_ heights: [Double], _ start: Int, _ end: Int, _ shift: Double, _ rough: Double)
        {
          var shape = Path()
          shape.move(to: pt(-5, 235))
          let count = Double(heights.count - 1)
          for x in stride(from: -5, through: 385, by: 1) {
            let u = (Double(x) + 6) / 392 * count
            let j = Int(u)
            let f = u - Double(j)
            let a = heights[j]
            let b = heights[j + 1]
            let delta =
              (sin(Double(x) * 0.53) + cos(Double(x) * 0.18) + sin(Double(x) * 1.8)) * rough
            let y = a + (b - a) * (1 - cos(f * .pi)) / 2 + shift * phase + delta
            shape.addLine(to: pt(Double(x), y))
          }
          shape.addLine(to: pt(385, 235))
          shape.closeSubpath()
          ctx.fill(
            shape,
            with: .linearGradient(
              Gradient(colors: [ink(start), ink(end)]), startPoint: pt(156, heights.min() ?? 0),
              endPoint: pt(156, 200)))
        }
        range(
          [45, 56, 78, 54, 68, 89, 70, 79, 90, 76, 92, 102, 85, 69, 82, 51], 0x82ACA0, 0xFCE0AF,
          2.5, 0.6)
        range([47, 63, 55, 92, 85, 109, 96, 116, 103, 95, 78, 95], 0x448B80, 0xD7D9A7, 1.7, 0.4)
        range([28, 44, 81, 95, 112, 123, 116, 105, 80], 0x1B756A, 0x90B798, 1, 0.26)
        range([127, 130, 129, 151, 147, 128, 112, 94, 78], 0x318979, 0x12463E, 0.9, 0.41)
        range([60, 80, 113, 123, 136, 161, 178], 0x136359, 0x063C36, 0.8, 0.18)
        range([104, 124, 149, 167, 160, 145, 134, 113], 0x135448, 0x042C26, 0, 0.5)
        var path = Path()
        path.move(to: pt(347, 230))
        path.addCurve(to: pt(276, 178), control1: pt(346, 202), control2: pt(237, 201))
        path.addCurve(to: pt(334, 128), control1: pt(309, 160), control2: pt(349, 152))
        path.addCurve(to: pt(259, 177), control1: pt(347, 153), control2: pt(274, 162))
        path.addCurve(to: pt(297, 230), control1: pt(216, 201), control2: pt(287, 206))
        ctx.fill(
          path,
          with: .linearGradient(
            .init(colors: [ink(0xFCBA68), ink(0xEC9058), ink(0xAF6B48)]), startPoint: pt(300, 126),
            endPoint: pt(319, 234)))
        for j in 0..<62 {
          let x = 348 + Double((j * 37) % 49)
          let y = 133 - (x - 348) * 0.4 + Double((j * 13) % 19)
          let h = Double(j * 23 % 37) + 7
          var tree = Path()
          tree.move(to: pt(x - 0.12 * h, y))
          tree.addLine(to: pt(x, y - h))
          tree.addLine(to: pt(x + 0.12 * h, y))
          ctx.fill(tree, with: .color(ink(0x103F34)))
        }
        if night {
          ctx.fill(
            Path(CGRect(x: 0, y: 0, width: 380, height: 230)),
            with: .linearGradient(
              .init(colors: [.clear, ink(0x09223A).opacity(0.52)]), startPoint: pt(200, 65),
              endPoint: pt(200, 160)))
        }
        // A distant runner on the bend. The actual recorded track is drawn separately.
        func limb(_ points: [CGPoint], _ width: CGFloat, _ color: Color) {
          var p = Path()
          p.addLines(points)
          ctx.stroke(
            p, with: .color(color),
            style: .init(lineWidth: width, lineCap: .round, lineJoin: .round))
        }
        ctx.translateBy(x: -13, y: -3)
        let shadow = ink(0x061F20)
        limb([pt(281, 178), pt(274, 185), pt(273, 193)], 3, shadow)
        limb([pt(281, 178), pt(287, 185), pt(282, 190)], 3.1, shadow)
        limb([pt(279, 166), pt(275, 171), pt(276, 176)], 2.5, shadow)
        limb([pt(284, 166), pt(289, 171), pt(291, 166)], 2.3, shadow)
        limb([pt(280, 177), pt(282, 167)], 7.7, ink(night ? 0xFFDC79 : 0xFF6535))
        limb([pt(281, 177), pt(282, 173)], 7.1, shadow)
        blob(CGRect(x: 279.6, y: 157, width: 6.4, height: 7), shadow)
        limb([pt(279, 160), pt(287, 160)], 1.7, shadow)
        limb([pt(272, 194), pt(275, 194)], 1.9, ink(0xFFF3CE))
        limb([pt(281, 190), pt(283, 191)], 1.9, ink(0xFFF3CE))
        ctx.translateBy(x: 13, y: 3)
        for j in 0..<(night ? 0 : 3) {
          let x = 222 + Double(j * 14) + phase * 7
          let y = 52 - Double(j % 2) * 7 + phase * 2
          var bird = Path()
          bird.move(to: pt(x, y))
          bird.addQuadCurve(to: pt(x + 4, y + 2), control: pt(x + 2, y))
          bird.addQuadCurve(to: pt(x + 9, y - 0.5), control: pt(x + 6, y - 1))
          ctx.stroke(bird, with: .color(Color.fir.opacity(0.65)), lineWidth: 1.1)
        }
        ctx.fill(
          box,
          with: .linearGradient(
            .init(colors: [ink(0x032F2B).opacity(0.90), ink(0x043932).opacity(0.61), .clear]),
            startPoint: pt(0, 126), endPoint: pt(263, 69)))
      }
    }.accessibilityHidden(true)
  }
}

struct ArrivalText: View {
  let title: String
  @State private var entered = false
  @Environment(\.accessibilityReduceMotion) var reduced
  var body: some View {
    HStack(spacing: 0) {
      ForEach(Array(title.enumerated()), id: \.offset) { i, ch in
        Text(String(ch)).opacity(entered || reduced ? 1 : 0)
          .offset(y: entered || reduced ? 0 : 8)
          .animation(
            reduced
              ? nil : .timingCurve(0.2, 0.84, 0.32, 1, duration: 0.38).delay(Double(i) * 0.035),
            value: entered)
      }
    }.onAppear { entered = true }.accessibilityElement(children: .ignore).accessibilityLabel(title)
  }
}

struct ProgressDial: View {
  var ratio: Double
  @State private var entered = false
  @Environment(\.accessibilityReduceMotion) var reduced
  var body: some View {
    let value = entered || reduced ? min(ratio, 1) : 0
    ZStack {
      Canvas { ctx, s in
        let radius = s.width / 2
        ctx.translateBy(x: radius, y: radius)
        for tick in 0..<80 {
          let length: CGFloat = tick % 5 == 0 ? 6 : 3
          let p = Path(
            CGRect(x: 0, y: 1 - radius, width: tick % 5 == 0 ? 1.35 : 0.8, height: length))
          ctx.fill(p, with: .color(Color.sub.opacity(tick % 5 == 0 ? 0.55 : 0.32)))
          ctx.rotate(by: .degrees(4.5))
        }
      }
      Circle().stroke(Color.sub.opacity(0.11), lineWidth: 7).padding(13)
      Circle().trim(from: 0, to: value)
        .stroke(
          AngularGradient(colors: [Color(rgb: 0x57C6A9), Color.leaf, Color.leaf], center: .center),
          style: .init(lineWidth: 7, lineCap: .round)
        ).padding(13).rotationEffect(.degrees(-90))
      if ratio > 0 {
        GeometryReader { proxy in
          Circle().fill(Color.tile).frame(width: 5, height: 5)
            .position(x: proxy.size.width / 2, y: 13)
            .rotationEffect(.degrees(360 * value))
        }
      }
      HStack(alignment: .lastTextBaseline, spacing: 1) {
        Text("\(Int((ratio*100).rounded()))").font(
          .system(size: 26, weight: .bold, design: .rounded)
        ).monospacedDigit()
          .contentTransition(.numericText(value: ratio))
        Text("%").font(.caption.bold())
      }.minimumScaleFactor(0.5).padding(.horizontal, 18)
    }.frame(width: 104, height: 104)
      .onAppear { entered = true }
      .animation(reduced ? nil : .timingCurve(0.22, 0.9, 0.32, 1, duration: 0.85), value: value)
      .accessibilityElement(children: .ignore).accessibilityLabel(
        "目标完成 \(Int((ratio*100).rounded()))%")
  }
}
