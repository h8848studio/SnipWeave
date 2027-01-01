import SwiftUI
import UniformTypeIdentifiers

struct ExportSettings: View {
  @AppStorage("saveFolder") var folder = ""
  @AppStorage("savePattern") var pattern = FileNaming.standard
  @AppStorage("saveFormat") var format = OutputFormat.png
  @AppStorage("jpegQuality") var quality = 0.9
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      GroupBox {
        VStack(alignment: .leading, spacing: 12) {
          HStack {
            Label(folder.isEmpty ? L("export.lastFolder") : NSString(string: folder).abbreviatingWithTildeInPath,
                  systemImage: "folder").lineLimit(1).truncationMode(.middle).help(folder)
            Spacer()
            Button(L("export.chooseFolder")) {
              let p = NSOpenPanel()
              p.canChooseDirectories = true
              p.canChooseFiles = false
              p.canCreateDirectories = true
              if p.runModal() == .OK, let url = p.url { folder = url.path }
            }
          }
          Divider()
          TextField(L("export.template"), text: $pattern)
          Text("{date}   {time}   {width}   {height}").font(.system(.caption, design: .monospaced))
          Text(FileNaming.name(pattern, width: 1280, height: 800) + "." + format.ext)
            .lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
        }.padding(10)
      }
      Picker(L("export.format"), selection: $format) {
        ForEach(OutputFormat.allCases, id: \.self) { f in Text(f.rawValue).tag(f) }
      }.pickerStyle(.segmented)
      if format == .jpeg {
        HStack {
          Text(L("export.quality"))
          Slider(value: $quality, in: 0.1...1, step: 0.05)
          Text("\(Int((quality*100).rounded()))%").monospacedDigit()
        }
        Text(L("export.jpegHint")).font(.caption)
      } else if format == .webp {
        Text(L("export.webpHint")).font(.caption)
      }
      Text(L("export.confirmHint")).foregroundStyle(.secondary)
      Button(L("settings.reset")) {
        folder = ""; pattern = FileNaming.standard; quality = 0.9; format = .png
      }
    }
  }
}
