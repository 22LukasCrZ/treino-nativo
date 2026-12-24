import SwiftUI
import UIKit
import PhotosUI
import UniformTypeIdentifiers

// MARK: - Imagem de capa do app (foto do Lucas)
//
// A capa é uma foto escolhida pelo Lucas (galeria ou arquivo),
// guardada redimensionada (máx. 1200px, JPEG) no sandbox e
// mostrada como banner no topo da tela de Treinos. Ela sincroniza
// iPhone <-> iPad pelo payload da pasta do iCloud Drive (ver
// Sync.swift): imagem em base64 + enquadramento + timestamp;
// remover a capa também sincroniza (timestamp mais novo sem imagem).
//
// ÍCONE da tela inicial é outra história: o iOS NÃO aceita foto
// qualquer como ícone — só ícones alternativos embutidos no app
// na compilação. Por isso a grade de ícones prontos em
// IconPickerView (setAlternateIconName).

struct SyncCover: Codable, Equatable {
    var imageBase64: String? // nil = capa removida
    var zoom: Double
    var offsetX: Double // -1...1
    var offsetY: Double // -1...1
    var updatedAt: Date
}

final class CoverSettings: ObservableObject {
    static let shared = CoverSettings()

    @Published var image: UIImage? = nil
    @Published var zoom: Double = 1.0
    @Published var offsetX: Double = 0
    @Published var offsetY: Double = 0
    // Sobe a cada mudança feita NESTE aparelho (gatilho da sincronização).
    @Published var revision: Int = 0

    private(set) var updatedAt: Date? = nil

    private var fileURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return dir.appendingPathComponent("capa.jpg")
    }

    init() {
        let defaults = UserDefaults.standard
        zoom = defaults.object(forKey: "cover.zoom") as? Double ?? 1.0
        offsetX = defaults.object(forKey: "cover.offsetX") as? Double ?? 0
        offsetY = defaults.object(forKey: "cover.offsetY") as? Double ?? 0
        let stamp = defaults.double(forKey: "cover.updatedAt")
        updatedAt = stamp > 0 ? Date(timeIntervalSince1970: stamp) : nil
        if let data = try? Data(contentsOf: fileURL) {
            image = UIImage(data: data)
        }
    }

    var hasCover: Bool { image != nil }

    // MARK: Mudanças locais (carimbam e disparam sincronização)

    func setImage(from data: Data) -> Bool {
        guard let original = UIImage(data: data),
              let resized = CoverSettings.downscaled(original, maxSide: 1200),
              let jpeg = resized.jpegData(compressionQuality: 0.82) else {
            return false
        }
        do {
            try jpeg.write(to: fileURL, options: [.atomic])
        } catch {
            return false
        }
        image = resized
        zoom = 1.0
        offsetX = 0
        offsetY = 0
        stampLocalChange()
        return true
    }

    func setFraming(zoom newZoom: Double, offsetX newX: Double, offsetY newY: Double) {
        guard image != nil else { return }
        zoom = min(max(newZoom, 1.0), 2.5)
        offsetX = min(max(newX, -1), 1)
        offsetY = min(max(newY, -1), 1)
        stampLocalChange()
    }

    func removeCover() {
        try? FileManager.default.removeItem(at: fileURL)
        image = nil
        zoom = 1.0
        offsetX = 0
        offsetY = 0
        stampLocalChange()
    }

    private func stampLocalChange() {
        updatedAt = Date()
        persistSettings()
        revision += 1
    }

    private func persistSettings() {
        let defaults = UserDefaults.standard
        defaults.set(zoom, forKey: "cover.zoom")
        defaults.set(offsetX, forKey: "cover.offsetX")
        defaults.set(offsetY, forKey: "cover.offsetY")
        defaults.set(updatedAt?.timeIntervalSince1970 ?? 0, forKey: "cover.updatedAt")
    }

    // MARK: Sincronização

    // nil = nunca mexeu na capa neste aparelho (não sobrescreve o outro).
    func syncCover() -> SyncCover? {
        guard let updatedAt = updatedAt else { return nil }
        var base64: String? = nil
        if image != nil, let data = try? Data(contentsOf: fileURL) {
            base64 = data.base64EncodedString()
        }
        return SyncCover(imageBase64: base64, zoom: zoom,
                         offsetX: offsetX, offsetY: offsetY, updatedAt: updatedAt)
    }

    // Aplica o que veio do outro aparelho sem disparar nova sincronização.
    func applyRemote(_ cover: SyncCover) {
        if let updatedAt = updatedAt, updatedAt >= cover.updatedAt { return }
        if let base64 = cover.imageBase64,
           let data = Data(base64Encoded: base64),
           let remoteImage = UIImage(data: data) {
            try? data.write(to: fileURL, options: [.atomic])
            image = remoteImage
        } else {
            try? FileManager.default.removeItem(at: fileURL)
            image = nil
        }
        zoom = min(max(cover.zoom, 1.0), 2.5)
        offsetX = min(max(cover.offsetX, -1), 1)
        offsetY = min(max(cover.offsetY, -1), 1)
        updatedAt = cover.updatedAt
        persistSettings()
    }

    static func downscaled(_ image: UIImage, maxSide: CGFloat) -> UIImage? {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > maxSide else {
            // Mesmo pequena, redesenha pra aplicar a orientação da foto.
            let renderer = UIGraphicsImageRenderer(size: size)
            return renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: size))
            }
        }
        let scale = maxSide / longest
        let newSize = CGSize(width: size.width * scale, height: size.height * scale)
        let renderer = UIGraphicsImageRenderer(size: newSize)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: newSize))
        }
    }
}

// MARK: - Banner da tela inicial

struct CoverBannerView: View {
    @EnvironmentObject var cover: CoverSettings
    var height: CGFloat = 190

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                if let image = cover.image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: height)
                        .scaleEffect(cover.zoom)
                        .offset(x: cover.offsetX * geo.size.width * 0.22,
                                y: cover.offsetY * height * 0.22)
                } else {
                    LinearGradient(
                        colors: [Theme.background, Theme.grena,
                                 Color(red: 0.85, green: 0.35, blue: 0.05)],
                        startPoint: .topLeading, endPoint: .bottomTrailing)
                    Image(systemName: "dumbbell.fill")
                        .font(.system(size: 120))
                        .foregroundColor(.white.opacity(0.16))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                        .padding(.trailing, 6)
                        .padding(.top, 2)
                }
                LinearGradient(
                    colors: [.clear, .black.opacity(0.72)],
                    startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Treino com música")
                        .appFont(size: 27, weight: .bold)
                        .foregroundColor(.white)
                    Text("Sem desculpa, monstro. Bora esmagar.")
                        .appFont(.subheadline)
                        .foregroundColor(.white.opacity(0.85))
                }
                .padding(16)
            }
            .frame(width: geo.size.width, height: height)
            .clipped()
        }
        .frame(height: height)
        .cornerRadius(20)
    }
}

// MARK: - Tela: imagem de capa

struct CoverSettingsView: View {
    @EnvironmentObject var cover: CoverSettings
    @State private var pickerItem: PhotosPickerItem?
    @State private var showFileImporter = false
    @State private var statusText = ""
    // Enquadramento em edição (só carimba ao soltar o slider).
    @State private var editZoom: Double = 1.0
    @State private var editX: Double = 0
    @State private var editY: Double = 0

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Escolhe uma foto tua pra capa do app, monstro. Ela aparece no topo da tela de Treinos e sincroniza pro iPad sozinha.")
                        .appFont(.subheadline)
                        .foregroundColor(.white.opacity(0.85))

                    CoverBannerView()
                        .environmentObject(cover)

                    PhotosPicker(selection: $pickerItem, matching: .images) {
                        Label(cover.hasCover ? "Trocar foto da galeria" : "Escolher foto da galeria",
                              systemImage: "photo.fill")
                            .appFont(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(Theme.grena)
                            .foregroundColor(.white)
                            .cornerRadius(14)
                    }
                    Button {
                        showFileImporter = true
                    } label: {
                        Label("Escolher arquivo de imagem", systemImage: "folder.fill")
                            .appFont(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
                            .background(Theme.card)
                            .foregroundColor(.white)
                            .cornerRadius(14)
                    }

                    if cover.hasCover {
                        framingCard
                        Button(role: .destructive) {
                            cover.removeCover()
                            statusText = "Capa removida. Voltou o banner padrão (e sincroniza a remoção)."
                        } label: {
                            Label("Remover capa e voltar ao padrão", systemImage: "trash")
                                .appFont(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Theme.card)
                                .cornerRadius(14)
                        }
                    }

                    if !statusText.isEmpty {
                        Text(statusText)
                            .appFont(.footnote)
                            .foregroundColor(Theme.green)
                    }

                    Text("A foto fica guardada só no teu aparelho e na tua pasta do iCloud Drive da sincronização, redimensionada pra não pesar. Ninguém mais vê.")
                        .appFont(.footnote)
                        .foregroundColor(.white.opacity(0.6))
                }
                .padding()
            }
        }
        .navigationTitle("Imagem de capa")
        .onAppear { syncEditors() }
        .onChange(of: pickerItem) { _, item in
            guard let item = item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    await MainActor.run {
                        if cover.setImage(from: data) {
                            syncEditors()
                            statusText = "Capa nova na área! Já vai sincronizar pro outro aparelho."
                        } else {
                            statusText = "Não consegui ler essa foto. Tenta outra."
                        }
                    }
                }
            }
        }
        .fileImporter(isPresented: $showFileImporter,
                      allowedContentTypes: [.image]) { result in
            if case .success(let url) = result {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url), cover.setImage(from: data) {
                    syncEditors()
                    statusText = "Capa nova na área! Já vai sincronizar pro outro aparelho."
                } else {
                    statusText = "Não consegui ler esse arquivo. Tenta outra imagem."
                }
            }
        }
    }

    private var framingCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Enquadramento").appFont(.title3, weight: .bold).foregroundColor(.white)
            Text("Zoom").appFont(.subheadline).foregroundColor(.white.opacity(0.8))
            Slider(value: $editZoom, in: 1.0...2.5) { editing in
                if !editing { applyFraming() }
            }
            Text("Mover pra esquerda / direita").appFont(.subheadline).foregroundColor(.white.opacity(0.8))
            Slider(value: $editX, in: -1...1) { editing in
                if !editing { applyFraming() }
            }
            Text("Mover pra cima / baixo").appFont(.subheadline).foregroundColor(.white.opacity(0.8))
            Slider(value: $editY, in: -1...1) { editing in
                if !editing { applyFraming() }
            }
            Text("A prévia lá em cima mostra como fica. Soltou o dedo, salvou e sincronizou.")
                .appFont(.footnote)
                .foregroundColor(.white.opacity(0.6))
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.card)
        .cornerRadius(14)
        .onChange(of: editZoom) { _, value in cover.zoom = value }
        .onChange(of: editX) { _, value in cover.offsetX = value }
        .onChange(of: editY) { _, value in cover.offsetY = value }
    }

    private func applyFraming() {
        cover.setFraming(zoom: editZoom, offsetX: editX, offsetY: editY)
    }

    private func syncEditors() {
        editZoom = cover.zoom
        editX = cover.offsetX
        editY = cover.offsetY
    }
}

// MARK: - Tela: ícone do app (alternativos embutidos)

struct AppIconOption: Identifiable {
    var id: String // nome do appiconset; "padrao" = ícone principal
    var name: String
    var previewName: String
    var alternateName: String? {
        id == "padrao" ? nil : id
    }
}

struct IconPickerView: View {
    @State private var currentName: String? = UIApplication.shared.alternateIconName
    @State private var statusText = ""

    static let options: [AppIconOption] = [
        AppIconOption(id: "padrao", name: "Padrão", previewName: "icon-preview-padrao"),
        AppIconOption(id: "AppIcon-Laranja", name: "Laranja", previewName: "icon-preview-laranja"),
        AppIconOption(id: "AppIcon-Neon", name: "Neon", previewName: "icon-preview-neon"),
        AppIconOption(id: "AppIcon-Grena", name: "Grená", previewName: "icon-preview-grena"),
        AppIconOption(id: "AppIcon-Azul", name: "Azul", previewName: "icon-preview-azul"),
        AppIconOption(id: "AppIcon-Preto", name: "Preto", previewName: "icon-preview-preto"),
        AppIconOption(id: "AppIcon-Chama", name: "Chama", previewName: "icon-preview-chama"),
        AppIconOption(id: "AppIcon-Verde", name: "Verde", previewName: "icon-preview-verde")
    ]

    private let columns = [GridItem(.flexible()), GridItem(.flexible()),
                           GridItem(.flexible()), GridItem(.flexible())]

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Escolhe o ícone que aparece na tela inicial do iPhone e do iPad. O iOS só deixa trocar entre ícones que já vêm dentro do app — foto qualquer como ícone ele não aceita. Por isso montei essas opções pra ti; tua foto vai na capa, dentro do app.")
                        .appFont(.subheadline)
                        .foregroundColor(.white.opacity(0.85))

                    LazyVGrid(columns: columns, spacing: 18) {
                        ForEach(IconPickerView.options) { option in
                            iconCell(option)
                        }
                    }
                    .padding()
                    .background(Theme.card)
                    .cornerRadius(16)

                    if !statusText.isEmpty {
                        Text(statusText)
                            .appFont(.footnote)
                            .foregroundColor(Theme.green)
                    }

                    Text("Ao trocar, o iPhone mostra um avisinho de confirmação — é do sistema, não tem como tirar. O ícone é por aparelho: escolhe em cada um se quiser igual nos dois.")
                        .appFont(.footnote)
                        .foregroundColor(.white.opacity(0.6))
                }
                .padding()
            }
        }
        .navigationTitle("Ícone do app")
        .onAppear { currentName = UIApplication.shared.alternateIconName }
    }

    private func iconCell(_ option: AppIconOption) -> some View {
        let isCurrent = currentName == option.alternateName
        return Button {
            apply(option)
        } label: {
            VStack(spacing: 7) {
                Image(option.previewName)
                    .resizable()
                    .aspectRatio(1, contentMode: .fit)
                    .cornerRadius(16)
                    .overlay(
                        RoundedRectangle(cornerRadius: 16)
                            .stroke(isCurrent ? Theme.green : Color.white.opacity(0.15),
                                    lineWidth: isCurrent ? 3 : 1))
                HStack(spacing: 4) {
                    if isCurrent {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(Theme.green)
                            .appFont(.footnote)
                    }
                    Text(option.name)
                        .appFont(.footnote, weight: isCurrent ? .bold : .regular)
                        .foregroundColor(.white)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func apply(_ option: AppIconOption) {
        guard UIApplication.shared.supportsAlternateIcons else {
            statusText = "Esse aparelho não aceita trocar o ícone."
            return
        }
        if currentName == option.alternateName {
            statusText = "Esse já é o ícone atual, monstro."
            return
        }
        UIApplication.shared.setAlternateIconName(option.alternateName) { error in
            DispatchQueue.main.async {
                if let error = error {
                    statusText = "Não deu pra trocar agora: " + error.localizedDescription
                } else {
                    currentName = option.alternateName
                    statusText = "Ícone \(option.name) aplicado! Confere na tela inicial."
                }
            }
        }
    }
}
