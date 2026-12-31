import AppKit
import SwiftUI

final class Options: ObservableObject {
  var changed: (() -> Void)?
  @Published var paused = false { didSet { changed?() } }
  @Published var index = 0 { didSet { save(index, "coat") } }
  @Published var size = 66.0 { didSet { save(size, "size") } }
  @Published var dot = true { didSet { save(dot, "dot") } }
  @Published var line = false { didSet { save(line, "line") } }
  @Published var light = true { didSet { save(light, "light") } }
  @Published var react = true { didSet { save(react, "react") } }
  @Published var nap = true { didSet { save(nap, "nap") } }
  @Published var perch = true { didSet { save(perch, "codexPerch") } }
  var coat: Coat { Coat.all[index] }
  init() {
    prefs.register(defaults: [
      "codexPerch": true, "size": 66.0, "dot": true, "light": true, "react": true, "nap": true,
    ])
    index = max(0, min(Coat.all.count - 1, prefs.integer(forKey: "coat")))
    size = max(38, min(112, prefs.double(forKey: "size")))
    dot = prefs.bool(forKey: "dot")
    line = prefs.bool(forKey: "line")
    light = prefs.bool(forKey: "light")
    react = prefs.bool(forKey: "react")
    perch = prefs.bool(forKey: "codexPerch")
    nap = prefs.bool(forKey: "nap")
  }
  private func save(_ value: Any, _ key: String) {
    if !smoke { prefs.set(value, forKey: key) }
    changed?()
  }
  lazy var icons: [CGImage] = {
    let r = Renderer(166)
    return Coat.all.map {
      r.draw(Rig(Pose(yaw: -0.31), $0)).cropping(to: CGRect(x: 32, y: 32, width: 102, height: 97))!
    }
  }()
}
private let ink = Color(red: 0.26, green: 0.185, blue: 0.15)
private let accent = Color(red: 0.87, green: 0.39, blue: 0.16)
private let paper = Color(red: 0.996, green: 0.977, blue: 0.945)
private let cream = Color(red: 0.968, green: 0.926, blue: 0.866)
private let peach = Color(red: 1, green: 0.888, blue: 0.788)

struct Portrait: View {
  @ObservedObject var options: Options
  @Binding var angle: Double
  var bones: Bool
  @State private var base: Double?
  @State private var render = Renderer(384)
  @State private var begin = Date()
  var body: some View {
    TimelineView(.animation(minimumInterval: 1 / (bones || base != nil ? 60 : 30))) { tick in
      let time = Float(tick.date.timeIntervalSince(begin))
      var pose = Pose(yaw: Float(angle))
      let _ = {
        pose.time = time
        if bones {
          pose.gait = time * 10.6
          pose.run = 0.93
          pose.look = 0.18 * sin(time * 2)
        }
        pose.blink = blink(time.truncatingRemainder(dividingBy: 3.8), 2.6)
        pose.tilt = 0.036 * sin(time * 2.4)
        pose.lift = 0.025 * sin(time * 3.4)
        if !bones && base == nil { pose.curious(time.truncatingRemainder(dividingBy: 8.65)) }
        render.lit = options.light
        render.outline = options.line ? 0.055 : 0
      }()
      let rig = Rig(pose, options.coat)
      let image = render.draw(rig)
      ZStack {
        Ellipse().fill(ink.opacity(0.17)).frame(width: 103, height: 12).blur(radius: 5).offset(
          y: 52)
        Image(decorative: image, scale: 2).resizable().frame(width: 206, height: 206).offset(y: 7)
          .opacity(bones ? 0.45 : 1)
        if bones {
          Canvas { context, size in
            func pt(_ p: V) -> CGPoint {
              let v = render.project(p)
              return CGPoint(x: v.x * 206 / 384, y: v.y * 206 / 384 + 7)
            }
            for (a, b) in rig.joints {
              let x = pt(a)
              let y = pt(b)
              var line = Path()
              line.move(to: x)
              line.addLine(to: y)
              context.stroke(line, with: .color(ink.opacity(0.8)), lineWidth: 1.5)
              for p in [x, y] {
                context.fill(
                  Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)),
                  with: .color(accent))
              }
            }
          }.frame(width: 206, height: 206)
        }
      }
      .frame(width: 184, height: 134)
      .contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 1)
          .onChanged { event in
            if base == nil { base = angle }
            angle = (base ?? 0) + event.translation.width * 0.028
          }
          .onEnded { _ in base = nil }
      )
      .help("左右拖动，查看各个角度")
    }
  }
}
struct Tray: View {
  @ObservedObject var options: Options
  unowned var controller: Controller
  @State private var angle = -0.55
  @State private var bones = false
  @State private var settings = false
  var body: some View {
    VStack(spacing: 12) {
      HStack(spacing: 8) {
        Image(systemName: "carrot.fill").foregroundStyle(accent)
        Text("团团光标").font(.system(size: 16, weight: .bold))
        Spacer()
        Button {
          options.paused.toggle()
        } label: {
          Image(systemName: options.paused ? "play.fill" : "pause.fill").frame(
            width: 26, height: 26)
        }.help(options.paused ? "继续跟随" : "暂停跟随")
        Button {
          settings.toggle()
        } label: {
          Image(systemName: settings ? "square.grid.2x2" : "slider.horizontal.3").frame(
            width: 26, height: 26)
        }.help(settings ? "选择花色" : "设置")
      }
      HStack(spacing: 0) {
        Portrait(options: options, angle: $angle, bones: bones)
        VStack(alignment: .leading, spacing: 6) {
          Text(options.coat.name).font(.system(size: 23, weight: .bold, design: .rounded))
          Text(options.coat.kind).font(.system(size: 12))
          Button {
            bones.toggle()
            angle = bones ? -1.20 : -0.55
          } label: {
            Label(bones ? "隐藏骨架" : "查看骨架", systemImage: "move.3d").font(.caption)
              .padding(.horizontal, 9).padding(.vertical, 5).background(
                .white.opacity(0.8), in: Capsule())
          }.padding(.top, 6)
        }.frame(maxWidth: .infinity, alignment: .leading)
      }.background(cream, in: RoundedRectangle(cornerRadius: 18))
      HStack(spacing: 7) {
        ForEach(Trick.allCases, id: \.self) { trick in
          Button {
            controller.perform(trick)
          } label: {
            VStack(spacing: 5) {
              Image(systemName: trick.symbol).font(.system(size: 16, weight: .medium))
                .foregroundStyle(accent)
              Text(trick.rawValue).font(.system(size: 11, weight: .medium))
            }.frame(maxWidth: .infinity).frame(height: 56)
              .background(.white, in: RoundedRectangle(cornerRadius: 13))
              .contentShape(Rectangle())
          }
        }
      }
      if settings {
        VStack(spacing: 8) {
          HStack {
            Text("大小")
            Slider(value: $options.size, in: 38...112, step: 2)
            Text("\(Int(options.size)) pt").monospacedDigit()
          }
          Toggle("圆点光标", isOn: $options.dot)
          Toggle("绒毛与光影", isOn: $options.light)
          Toggle("白色描边", isOn: $options.line)
          Toggle("响应点按、滚动和晃动", isOn: $options.react)
          Toggle("静止 12 秒后打盹", isOn: $options.nap)
          Divider()
          Toggle("吸附到 Codex 输入框", isOn: $options.perch)
          if options.perch {
            HStack(spacing: 11) {
              Button("校准上沿") { controller.beginCalibration() }.help("点这里后，18 秒内点一下 Codex 输入框上沿中点")
              if controller.calibrated {
                Button("恢复自动") { controller.forgetCalibration() }
              } else if !controller.hasAccessibility {
                Button("启用辅助功能定位") { controller.requestLocation() }.help("可选。允许后只用编辑区的几何位置，不读取文字")
              } else {
                Text("辅助功能可用").foregroundColor(.secondary)
              }
            }.font(.caption).foregroundColor(accent)
            Text("校准时，请在 18 秒内点一下输入框上沿中点。").font(.caption2).foregroundColor(.secondary)
          }
        }.toggleStyle(.switch).controlSize(.small).frame(minHeight: 186)
      } else {
        HStack {
          Text("选一只小猪").font(.headline)
          Spacer()
          Text("\(options.index+1) / \(Coat.all.count)").monospacedDigit().font(.caption).opacity(
            0.58)
        }
        ScrollViewReader { proxy in
          ScrollView {
            LazyVGrid(
              columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6
            ) {
              ForEach(Coat.all.indices, id: \.self) { i in
                let active = options.index == i
                Button {
                  options.index = i
                  angle = -0.55
                } label: {
                  VStack(spacing: 0) {
                    Image(decorative: options.icons[i], scale: 2).resizable().scaledToFit().frame(
                      height: 48)
                    Text(Coat.all[i].name).font(.system(size: 11, weight: active ? .bold : .medium))
                  }.frame(maxWidth: .infinity).frame(height: 76)
                    .background(active ? peach : .white, in: RoundedRectangle(cornerRadius: 13))
                    .overlay(
                      RoundedRectangle(cornerRadius: 13).strokeBorder(
                        active ? accent : .clear, lineWidth: 1.5)
                    )
                    .contentShape(Rectangle())
                }.help(Coat.all[i].kind).id(i)
              }
            }
          }.frame(height: 158).onAppear { proxy.scrollTo(options.index, anchor: .center) }
        }
      }
      Divider()
      HStack {
        Text(options.paused ? "已暂停跟随" : "单击喂食 · 双击跳跃 · 滚动转身").font(.system(size: 11)).opacity(0.72)
        Spacer()
        Button("退出") { NSApp.terminate(nil) }.font(.system(size: 12, weight: .medium))
      }
    }
    .buttonStyle(.plain).padding(16).frame(width: 352).background(paper).foregroundStyle(ink)
    .tint(accent).environment(\.colorScheme, .light)
  }
}
