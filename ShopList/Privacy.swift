import SwiftUI

struct PrivacyView: View {
  var body: some View {
    List {
      Section(L("release.localTitle")) {
        Text(L("release.local"))
        Text(L("release.backupPrivacy"))
      }
      Section(L("release.cloudTitle")) {
        Text(L("release.cloud"))
        Text(L("stock.estimatePrivacy"))
        Text(L("release.modelChoice") + " " + L("source." + Provider.current.rawValue))
        Text(L("release.credentials"))
      }
      Section(L("release.deviceTitle")) {
        Text(L("release.permissions"))
        Text(L("release.signature"))
      }
      Section {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        Text("ShopList \(version) (\(build))").font(.footnote).foregroundStyle(.secondary)
      }
    }.navigationTitle(L("release.privacy"))
  }
}
