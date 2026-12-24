import SwiftUI

// Imagens dos exercícios geradas por IA (mesmo estilo, fundo azul/grená),
// embutidas no Assets.xcassets. Exercício sem imagem própria cai no
// fallback do grupo muscular.
enum ExerciseImages {
    static func assetName(for exerciseName: String) -> String {
        let n = normalize(exerciseName)

        // Específicos primeiro (ordem importa).
        if n.contains("supino inclinado") { return "ex-supino-inclinado" }
        if n.contains("supino") { return "ex-supino-reto" }
        if n.contains("crucifixo") || n.contains("peck deck") || n.contains("voador") {
            return "ex-crucifixo"
        }
        if n.contains("triceps corda") { return "ex-triceps-corda" }
        if n.contains("triceps testa") || n.contains("testa") { return "ex-triceps-testa" }
        if n.contains("triceps") { return "ex-triceps-polia" }
        if n.contains("puxada") { return "ex-puxada" }
        if n.contains("barra fixa") || n.contains("pull up") || n.contains("pull-up") {
            return "ex-barra-fixa"
        }
        if n.contains("remada unilateral") || n.contains("serrote") { return "ex-remada-unilateral" }
        if n.contains("remada") { return "ex-remada-curvada" }
        if n.contains("rosca martelo") { return "ex-rosca-martelo" }
        if n.contains("rosca alternada") { return "ex-rosca-alternada" }
        if n.contains("rosca") { return "ex-rosca-direta" }
        if n.contains("agachamento") { return "ex-agachamento" }
        if n.contains("leg press") { return "ex-leg-press" }
        if n.contains("extensora") { return "ex-extensora" }
        if n.contains("flexora") { return "ex-flexora" }
        if n.contains("panturrilha") || n.contains("gemeos") { return "ex-panturrilha" }
        if n.contains("levantamento terra") || n.contains("deadlift") || n.contains("stiff") {
            return "ex-levantamento-terra"
        }
        if n.contains("desenvolvimento") { return "ex-desenvolvimento" }
        if n.contains("elevacao lateral") { return "ex-elevacao-lateral" }
        if n.contains("elevacao frontal") { return "ex-elevacao-frontal" }
        if n.contains("encolhimento") { return "ex-encolhimento" }
        if n.contains("flexao") { return "ex-flexao" }

        // Fallback por grupo muscular (exercício novo da IA/usuário).
        if n.contains("peito") || n.contains("peitoral") { return "ex-supino-reto" }
        if n.contains("costas") || n.contains("dorsal") || n.contains("lat") { return "ex-puxada" }
        if n.contains("perna") || n.contains("quadriceps") || n.contains("posterior")
            || n.contains("gluteo") || n.contains("coxa") { return "ex-agachamento" }
        if n.contains("ombro") || n.contains("deltoide") || n.contains("trapezio") {
            return "ex-desenvolvimento"
        }
        if n.contains("biceps") { return "ex-rosca-direta" }
        if n.contains("abdomen") || n.contains("abdominal") || n.contains("core") {
            return "ex-flexao"
        }
        return "ex-flexao"
    }

    private static func normalize(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive],
                     locale: Locale(identifier: "pt-BR"))
            .lowercased()
    }
}

struct ExerciseSelection: Identifiable {
    var id = UUID()
    var name: String
    var detail: String = ""
}

struct ExerciseThumb: View {
    var exerciseName: String
    var width: CGFloat = 46
    var height: CGFloat = 58

    var body: some View {
        Image(ExerciseImages.assetName(for: exerciseName))
            .resizable()
            .scaledToFill()
            .frame(width: width, height: height)
            .clipped()
            .cornerRadius(10)
    }
}

struct ExerciseImageDetailView: View {
    var selection: ExerciseSelection
    @Environment(\.dismiss) var dismiss

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 14) {
                        Image(ExerciseImages.assetName(for: selection.name))
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 420)
                            .cornerRadius(18)
                        Text(selection.name)
                            .appFont(.title2, weight: .bold)
                            .foregroundColor(.white)
                            .multilineTextAlignment(.center)
                        if !selection.detail.isEmpty {
                            Text(selection.detail)
                                .appFont(.body)
                                .foregroundColor(.white.opacity(0.8))
                                .multilineTextAlignment(.center)
                        }
                        Text("Técnica primeiro, monstro: postura firme, movimento controlado, sem roubar na repetição.")
                            .appFont(.subheadline)
                            .foregroundColor(Theme.green)
                            .multilineTextAlignment(.center)
                    }
                    .padding()
                }
            }
            .navigationTitle("Exercício")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fechar") { dismiss() }
                }
            }
        }
    }
}
