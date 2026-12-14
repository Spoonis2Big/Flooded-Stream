import SwiftUI

/// Xtream Codes login, or an M3U playlist URL plus an optional XMLTV guide URL. A native grouped form.
struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// First run: no Cancel, and nothing to go back to.
    var firstRun = false

    @State private var draft = SourceSettings()
    @State private var loaded = false

    var body: some View {
        Form {
            if firstRun {
                Section {
                    VStack(spacing: 10) {
                        Image("Logo")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 84, height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                        Text("Flooded Stream").font(.title2.bold())
                        Text("Sign in with the details your IPTV provider gave you.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                }
                .listRowBackground(Color.clear)
            }

            Section {
                Picker("Provider", selection: $draft.mode) {
                    Text("Xtream Codes").tag(SourceSettings.Mode.xtream)
                    Text("M3U Playlist").tag(SourceSettings.Mode.playlist)
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            } header: {
                Text("Provider")
            }

            Section {
                switch draft.mode {
                case .xtream:
                    field("Server", "http://host:port", $draft.server, keyboard: .URL)
                    field("Username", "Required", $draft.username)
                    LabeledContent("Password") {
                        SecureField("Required", text: $draft.password)
                            .textContentType(.password)
                            .multilineTextAlignment(.trailing)
                    }
                case .playlist:
                    field("Playlist", "https://…/playlist.m3u", $draft.playlistUrl, keyboard: .URL)
                }
            } footer: {
                Text(draft.mode == .xtream
                     ? "The login your provider gave you. Live TV, the TV guide, movies and series all come from it."
                     : "A playlist URL. A get.php link is recognised as an Xtream login.")
            }

            Section {
                field("XMLTV URL", draft.mode == .xtream ? "From the login" : "Optional", $draft.guideUrl, keyboard: .URL)
            } header: {
                Text("TV Guide")
            } footer: {
                Text("Plain or .gz. Leave empty to use the provider's guide.")
            }

            Section {
                field("TMDB key", "Optional", $draft.tmdbKey)
            } header: {
                Text("Movie & Series Details")
            } footer: {
                Text("Fills in posters, plots, cast and ratings your provider leaves out. Get a free key at themoviedb.org: sign up, then Settings › API. Either the API key or the read access token works. This product uses the TMDB API but is not endorsed or certified by TMDB.")
            }

            Section {
                Toggle("Fill missing logos", isOn: $draft.iptvOrgLogos)
            } header: {
                Text("Channel Logos")
            } footer: {
                Text("Gives channels with no logo one from the public iptv-org channel database, matched by guide id, call sign or name in the channel's own country. Downloads about 14 MB once a week.")
            }

            Section {
                Button {
                    model.save(draft)
                    if !firstRun { dismiss() }
                } label: {
                    Text("Load Channels").font(.headline).frame(maxWidth: .infinity)
                }
                .disabled(!draft.isConfigured)
            }

            Section {
                Text("Flooded Stream \(Bundle.main.shortVersion)\nA player: it comes with no channels.")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .listRowBackground(Color.clear)
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle(firstRun ? "" : "Settings")
        .navigationBarTitleDisplayMode(firstRun ? .inline : .large)
        .toolbar(firstRun ? .hidden : .visible, for: .navigationBar)
        .darkNavigationBar()
        .onAppear {
            if !loaded {
                draft = model.settings
                loaded = true
            }
        }
    }

    private func field(_ label: String, _ placeholder: String, _ text: Binding<String>, keyboard: UIKeyboardType = .default) -> some View {
        LabeledContent(label) {
            TextField(placeholder, text: text)
                .keyboardType(keyboard)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .multilineTextAlignment(.trailing)
        }
    }
}

extension Bundle {
    var shortVersion: String { infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0" }
}
