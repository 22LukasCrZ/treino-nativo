import SwiftUI

// MARK: - Aparência: fonte, tamanho e peso escolhidos pelo Lucas
// Persistido no UserDefaults e aplicado no app inteiro via .appFont().

struct FontOption: Identifiable {
    var id: String
    var name: String
    var note: String
}

final class FontSettings: ObservableObject {
    @Published var familyId: String {
        didSet { UserDefaults.standard.set(familyId, forKey: "appearance.fontFamily") }
    }
    @Published var sizeId: String {
        didSet { UserDefaults.standard.set(sizeId, forKey: "appearance.fontSize") }
    }
    @Published var weightId: String {
        didSet { UserDefaults.standard.set(weightId, forKey: "appearance.fontWeight") }
    }

    init() {
        familyId = UserDefaults.standard.string(forKey: "appearance.fontFamily") ?? "padrao"
        sizeId = UserDefaults.standard.string(forKey: "appearance.fontSize") ?? "medio"
        weightId = UserDefaults.standard.string(forKey: "appearance.fontWeight") ?? "normal"
    }

    static let families: [FontOption] = [
        FontOption(id: "padrao", name: "Padrão (SF)", note: "A fonte do iPhone, limpa e legível"),
        FontOption(id: "arredondada", name: "Arredondada", note: "SF Rounded, mais amigável"),
        FontOption(id: "serifada", name: "Serifada (New York)", note: "Clássica, tipo jornal"),
        FontOption(id: "mono", name: "Mono (espaçada)", note: "SF Mono, cara de cronômetro"),
        FontOption(id: "avenir", name: "Avenir Next", note: "Geométrica e moderna"),
        FontOption(id: "futura", name: "Futura", note: "Geométrica clássica, bem marcante"),
        FontOption(id: "georgia", name: "Georgia", note: "Serifada quente, ótima pra ler"),
        FontOption(id: "menlo", name: "Menlo", note: "Mono clássica do sistema")
    ]

    static let sizes: [FontOption] = [
        FontOption(id: "pequeno", name: "Pequeno", note: ""),
        FontOption(id: "medio", name: "Médio", note: ""),
        FontOption(id: "grande", name: "Grande", note: ""),
        FontOption(id: "extra", name: "Extra grande", note: "")
    ]

    static let weights: [FontOption] = [
        FontOption(id: "leve", name: "Leve", note: ""),
        FontOption(id: "normal", name: "Normal", note: ""),
        FontOption(id: "forte", name: "Forte", note: "")
    ]

    var scale: CGFloat {
        switch sizeId {
        case "pequeno": return 0.9
        case "grande": return 1.15
        case "extra": return 1.3
        default: return 1.0
        }
    }

    private func baseSize(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: return 34
        case .title: return 28
        case .title2: return 22
        case .title3: return 20
        case .headline: return 17
        case .body: return 17
        case .callout: return 16
        case .subheadline: return 15
        case .footnote: return 13
        case .caption: return 12
        case .caption2: return 11
        @unknown default: return 17
        }
    }

    private func adjustedWeight(_ requested: Font.Weight?) -> Font.Weight {
        let base = requested ?? .regular
        if base == .bold || base == .heavy || base == .black { return base }
        switch weightId {
        case "leve": return requested == nil ? .light : base
        case "forte": return .semibold
        default: return base
        }
    }

    func font(_ style: Font.TextStyle, weight: Font.Weight? = nil) -> Font {
        makeFont(size: baseSize(style) * scale, weight: adjustedWeight(weight))
    }

    func font(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        makeFont(size: size * scale, weight: adjustedWeight(weight))
    }

    // Fonte de prévia numa família específica (lista de opções).
    func previewFont(familyId: String, size: CGFloat = 19) -> Font {
        makeFont(size: size, weight: .semibold, family: familyId)
    }

    private func makeFont(size: CGFloat, weight: Font.Weight) -> Font {
        makeFont(size: size, weight: weight, family: familyId)
    }

    private func makeFont(size: CGFloat, weight: Font.Weight, family: String) -> Font {
        switch family {
        case "arredondada":
            return .system(size: size, weight: weight, design: .rounded)
        case "serifada":
            return .system(size: size, weight: weight, design: .serif)
        case "mono":
            return .system(size: size, weight: weight, design: .monospaced)
        case "avenir":
            return .custom(customName(base: "AvenirNext", weight: weight), size: size)
        case "futura":
            return .custom(weight == .bold || weight == .heavy || weight == .black
                           ? "Futura-Bold" : "Futura-Medium", size: size)
        case "georgia":
            return .custom(weight == .bold || weight == .heavy || weight == .black
                           || weight == .semibold ? "Georgia-Bold" : "Georgia", size: size)
        case "menlo":
            return .custom(weight == .bold || weight == .heavy || weight == .black
                           || weight == .semibold ? "Menlo-Bold" : "Menlo-Regular", size: size)
        default:
            return .system(size: size, weight: weight, design: .default)
        }
    }

    private func customName(base: String, weight: Font.Weight) -> String {
        if weight == .bold || weight == .heavy || weight == .black { return base + "-Bold" }
        if weight == .semibold { return base + "-DemiBold" }
        if weight == .medium { return base + "-Medium" }
        if weight == .light || weight == .thin || weight == .ultraLight {
            return base + "-UltraLight"
        }
        return base + "-Regular"
    }
}

// Aplica a fonte escolhida respeitando o estilo pedido na tela.
private struct AppFontModifier: ViewModifier {
    @EnvironmentObject var fonts: FontSettings
    var style: Font.TextStyle
    var weight: Font.Weight?

    func body(content: Content) -> some View {
        content.font(fonts.font(style, weight: weight))
    }
}

private struct AppFontSizeModifier: ViewModifier {
    @EnvironmentObject var fonts: FontSettings
    var size: CGFloat
    var weight: Font.Weight

    func body(content: Content) -> some View {
        content.font(fonts.font(size: size, weight: weight))
    }
}

extension View {
    func appFont(_ style: Font.TextStyle, weight: Font.Weight? = nil) -> some View {
        modifier(AppFontModifier(style: style, weight: weight))
    }

    func appFont(size: CGFloat, weight: Font.Weight = .regular) -> some View {
        modifier(AppFontSizeModifier(size: size, weight: weight))
    }
}

// MARK: - Tela de aparência

struct AppearanceView: View {
    @EnvironmentObject var fonts: FontSettings
    @EnvironmentObject var timerSettings: RestTimerSettings
    @EnvironmentObject var personalSettings: PersonalSettings
    @EnvironmentObject var voice: VoiceManager
    @EnvironmentObject var sync: SyncEngine
    @EnvironmentObject var cover: CoverSettings

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        NavigationLink {
                            SyncView()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: sync.enabled && sync.hasFolder
                                      ? "checkmark.icloud.fill" : "icloud")
                                    .foregroundColor(sync.enabled && sync.hasFolder
                                                     ? Theme.green : .white.opacity(0.6))
                                    .appFont(size: 28)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Sincronização iPhone e iPad")
                                        .appFont(.headline, weight: .bold)
                                        .foregroundColor(.white)
                                    Text(sync.statusText)
                                        .appFont(.footnote)
                                        .foregroundColor(.white.opacity(0.65))
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .foregroundColor(.white.opacity(0.4))
                            }
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.card)
                            .cornerRadius(14)
                        }

                        NavigationLink {
                            CoverSettingsView()
                        } label: {
                            HStack(spacing: 12) {
                                if let coverImage = cover.image {
                                    Image(uiImage: coverImage)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 54, height: 54)
                                        .clipped()
                                        .cornerRadius(12)
                                } else {
                                    Image(systemName: "photo.fill")
                                        .foregroundColor(.white.opacity(0.6))
                                        .appFont(size: 28)
                                        .frame(width: 54, height: 54)
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Imagem de capa")
                                        .appFont(.headline, weight: .bold)
                                        .foregroundColor(.white)
                                    Text(cover.hasCover
                                         ? "Tua foto no topo da tela de Treinos. Toca pra trocar ou ajustar."
                                         : "Escolhe uma foto tua pra capa do app. Sincroniza pro iPad.")
                                        .appFont(.footnote)
                                        .foregroundColor(.white.opacity(0.65))
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .foregroundColor(.white.opacity(0.4))
                            }
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.card)
                            .cornerRadius(14)
                        }

                        NavigationLink {
                            IconPickerView()
                        } label: {
                            HStack(spacing: 12) {
                                Image("icon-preview-padrao")
                                    .resizable()
                                    .frame(width: 54, height: 54)
                                    .cornerRadius(12)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Ícone do app")
                                        .appFont(.headline, weight: .bold)
                                        .foregroundColor(.white)
                                    Text("8 opções de ícone pra tela inicial: laranja, neon, chama e mais.")
                                        .appFont(.footnote)
                                        .foregroundColor(.white.opacity(0.65))
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .foregroundColor(.white.opacity(0.4))
                            }
                            .padding()
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Theme.card)
                            .cornerRadius(14)
                        }

                        Text("Escolhe a fonte do app, monstro. Vale pra todas as telas e fica salvo.")
                            .appFont(.subheadline)
                            .foregroundColor(.white.opacity(0.8))

                        Text("Fonte").appFont(.title3, weight: .bold).foregroundColor(.white)
                        ForEach(FontSettings.families) { option in
                            Button {
                                fonts.familyId = option.id
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text("Bora treinar, Lucas!")
                                            .font(fonts.previewFont(familyId: option.id))
                                            .foregroundColor(.white)
                                        Text("\(option.name) · \(option.note)")
                                            .appFont(.footnote)
                                            .foregroundColor(.white.opacity(0.6))
                                    }
                                    Spacer()
                                    Image(systemName: fonts.familyId == option.id
                                          ? "checkmark.circle.fill" : "circle")
                                        .foregroundColor(fonts.familyId == option.id
                                                         ? Theme.green : .white.opacity(0.4))
                                        .appFont(size: 24)
                                }
                                .padding()
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(fonts.familyId == option.id
                                            ? Theme.grena.opacity(0.55) : Theme.card)
                                .cornerRadius(14)
                            }
                        }

                        Text("Tamanho").appFont(.title3, weight: .bold).foregroundColor(.white)
                        Picker("Tamanho", selection: $fonts.sizeId) {
                            ForEach(FontSettings.sizes) { option in
                                Text(option.name).tag(option.id)
                            }
                        }
                        .pickerStyle(.segmented)

                        Text("Peso").appFont(.title3, weight: .bold).foregroundColor(.white)
                        Picker("Peso", selection: $fonts.weightId) {
                            ForEach(FontSettings.weights) { option in
                                Text(option.name).tag(option.id)
                            }
                        }
                        .pickerStyle(.segmented)

                        Text("Timer de descanso").appFont(.title3, weight: .bold).foregroundColor(.white)
                        ForEach(RestTimerSettings.styles) { option in
                            Button {
                                timerSettings.styleId = option.id
                            } label: {
                                HStack(spacing: 12) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(option.name)
                                            .appFont(.headline)
                                            .foregroundColor(.white)
                                        Text(option.note)
                                            .appFont(.footnote)
                                            .foregroundColor(.white.opacity(0.6))
                                    }
                                    Spacer()
                                    Image(systemName: timerSettings.styleId == option.id
                                          ? "checkmark.circle.fill" : "circle")
                                        .foregroundColor(timerSettings.styleId == option.id
                                                         ? Theme.green : .white.opacity(0.4))
                                        .appFont(size: 24)
                                }
                                .padding()
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(timerSettings.styleId == option.id
                                            ? Theme.grena.opacity(0.55) : Theme.card)
                                .cornerRadius(14)
                            }
                        }
                        RestTimerView(remaining: 45, total: 60, paused: false,
                                      nextText: "Depois: Supino reto, série 2 de 4.",
                                      compact: true)
                        Text("Prévia do estilo escolhido. No treino ele conta de verdade, com +15s, pausar e pular.")
                            .appFont(.footnote)
                            .foregroundColor(.white.opacity(0.6))

                        Text("Personal ao vivo no treino").appFont(.title3, weight: .bold).foregroundColor(.white)
                        Text("Quanto o personal fala incentivando durante a sessão. Dá pra silenciar rapidinho na tela do treino também.")
                            .appFont(.footnote)
                            .foregroundColor(.white.opacity(0.65))
                        ForEach(PersonalIntensity.allCases) { option in
                            Button {
                                personalSettings.intensityId = option.id
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: option == .desligado ? "speaker.slash.fill"
                                          : option == .leve ? "speaker.wave.1.fill"
                                          : option == .raiz ? "flame.fill" : "flame.circle.fill")
                                        .foregroundColor(option == .desligado
                                                         ? .white.opacity(0.5) : .orange)
                                        .appFont(size: 22)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(option.name)
                                            .appFont(.headline)
                                            .foregroundColor(.white)
                                        Text(option.note)
                                            .appFont(.footnote)
                                            .foregroundColor(.white.opacity(0.6))
                                            .multilineTextAlignment(.leading)
                                    }
                                    Spacer()
                                    Image(systemName: personalSettings.intensityId == option.id
                                          ? "checkmark.circle.fill" : "circle")
                                        .foregroundColor(personalSettings.intensityId == option.id
                                                         ? Theme.green : .white.opacity(0.4))
                                        .appFont(size: 24)
                                }
                                .padding()
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(personalSettings.intensityId == option.id
                                            ? Theme.grena.opacity(0.55) : Theme.card)
                                .cornerRadius(14)
                            }
                        }
                        if personalSettings.intensity != .desligado {
                            Button {
                                voice.speak(LivePhrases.pick("start", LivePhrases.start)
                                            + " É assim que eu vou te acompanhar no treino, monstro.")
                            } label: {
                                Label("Ouvir como fica", systemImage: "speaker.wave.3.fill")
                                    .appFont(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Theme.card)
                                    .foregroundColor(.white)
                                    .cornerRadius(14)
                            }
                        }

                        VoiceCommandsHelpLink()

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Prévia").appFont(.headline).foregroundColor(.white)
                            Text("Supino reto 4x8-12 · descanso 90s")
                                .appFont(.body).foregroundColor(.white.opacity(0.9))
                            Text("Descanso acabou, Lucas! Volta pra barra, sem migué.")
                                .appFont(.subheadline).foregroundColor(Theme.green)
                        }
                        .padding()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.card)
                        .cornerRadius(14)
                    }
                    .padding()
                }
            }
            .navigationTitle("Aparência")
        }
    }
}


struct VoiceCommandsHelpLink: View {
    @State private var showHelp: Bool = false
    var body: some View {
        Button {
            showHelp = true
        } label: {
            Label("Comandos de voz — ver exemplos", systemImage: "mic.fill")
                .appFont(.headline)
                .foregroundColor(.white)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(Theme.card)
                .cornerRadius(14)
        }
        .sheet(isPresented: $showHelp) {
            VoiceCommandsHelpView()
        }
    }
}
