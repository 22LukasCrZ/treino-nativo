import SwiftUI

// MARK: - Estilos do timer de descanso (escolhidos em Aparência)

struct RestTimerStyleOption: Identifiable {
    var id: String
    var name: String
    var note: String
}

final class RestTimerSettings: ObservableObject {
    @Published var styleId: String {
        didSet { UserDefaults.standard.set(styleId, forKey: "appearance.restTimerStyle") }
    }

    init() {
        styleId = UserDefaults.standard.string(forKey: "appearance.restTimerStyle") ?? "relogio"
    }

    static let styles: [RestTimerStyleOption] = [
        RestTimerStyleOption(id: "relogio", name: "Relógio do iOS",
                             note: "Anel laranja sobre fundo preto, igual ao app Relógio"),
        RestTimerStyleOption(id: "padrao", name: "Azul e grená",
                             note: "O visual clássico do app"),
        RestTimerStyleOption(id: "neon", name: "Anel neon",
                             note: "Anel brilhante verde-azulado"),
        RestTimerStyleOption(id: "barra", name: "Barra grande",
                             note: "Barra de progresso bem visível de longe"),
        RestTimerStyleOption(id: "gigante", name: "Números gigantes",
                             note: "Minimalista, só o tempo enorme"),
        RestTimerStyleOption(id: "retro", name: "Analógico retrô",
                             note: "Mostrador com ponteiro e marcadores")
    ]
}

// Timer de descanso. A contagem é por timestamp (data final) na
// SessionView; aqui só desenha e chama os botões.
struct RestTimerView: View {
    var remaining: Double
    var total: Double
    var paused: Bool
    var nextText: String
    var compact: Bool = false
    var onPauseToggle: () -> Void = {}
    var onSkip: () -> Void = {}
    var onAdd15: () -> Void = {}

    @EnvironmentObject var timerSettings: RestTimerSettings

    private var fraction: Double {
        guard total > 0 else { return 0 }
        return min(max(remaining / total, 0), 1)
    }

    private var timeText: String {
        let seconds = max(0, Int(ceil(remaining)))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    var body: some View {
        switch timerSettings.styleId {
        case "padrao": padraoStyle
        case "neon": neonStyle
        case "barra": barraStyle
        case "gigante": giganteStyle
        case "retro": retroStyle
        default: relogioStyle
        }
    }

    // MARK: Botões comuns (+15s / Pausar-Continuar / Pular)

    private func commonButtons(accent: Color) -> some View {
        HStack(spacing: 12) {
            Button("+15s") { onAdd15() }
                .buttonStyle(.bordered)
                .tint(accent)
            Button(paused ? "Continuar" : "Pausar") { onPauseToggle() }
                .buttonStyle(.bordered)
                .tint(accent)
            Button("Pular descanso") { onSkip() }
                .buttonStyle(.borderedProminent)
                .tint(accent)
        }
        .appFont(.subheadline, weight: .semibold)
    }

    private var nextLabel: some View {
        Text(nextText)
            .appFont(.subheadline)
            .foregroundColor(.white.opacity(0.75))
            .multilineTextAlignment(.center)
    }

    // MARK: Relógio do iOS — anel laranja, fundo preto, botões redondos

    private var relogioStyle: some View {
        VStack(spacing: compact ? 10 : 18) {
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.14), lineWidth: compact ? 7 : 10)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(Color.orange,
                            style: StrokeStyle(lineWidth: compact ? 7 : 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 0.25), value: fraction)
                VStack(spacing: 2) {
                    Text(timeText)
                        .font(.system(size: compact ? 40 : 64, weight: .light, design: .default))
                        .foregroundColor(.white)
                        .monospacedDigit()
                    if !compact {
                        Text(paused ? "Pausado" : "Descanso")
                            .font(.subheadline)
                            .foregroundColor(.orange)
                    }
                }
            }
            .frame(width: compact ? 150 : 250, height: compact ? 150 : 250)

            if !compact { nextLabel }

            HStack(spacing: compact ? 26 : 44) {
                roundButton(title: paused ? "Continuar" : "Pausar",
                            color: Color.orange.opacity(0.25), textColor: .orange) {
                    onPauseToggle()
                }
                roundButton(title: "+15s",
                            color: Color.white.opacity(0.14), textColor: .white) {
                    onAdd15()
                }
                roundButton(title: "Pular",
                            color: Color.white.opacity(0.14), textColor: .white) {
                    onSkip()
                }
            }
        }
        .padding(compact ? 12 : 20)
        .frame(maxWidth: .infinity)
        .background(Color.black)
        .cornerRadius(22)
    }

    private func roundButton(title: String, color: Color, textColor: Color,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: compact ? 13 : 16, weight: .medium))
                .foregroundColor(textColor)
                .frame(width: compact ? 62 : 82, height: compact ? 62 : 82)
                .background(color)
                .clipShape(Circle())
        }
    }

    // MARK: Padrão azul/grená (visual original do app)

    private var padraoStyle: some View {
        VStack(spacing: 12) {
            Text(paused ? "DESCANSO PAUSADO" : "DESCANSO")
                .appFont(.headline).foregroundColor(.white.opacity(0.7))
            Text(timeText)
                .appFont(size: compact ? 48 : 76, weight: .bold)
                .foregroundColor(.white)
                .monospacedDigit()
            if !compact { nextLabel }
            commonButtons(accent: Theme.accent)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(Theme.grena.opacity(0.45))
        .cornerRadius(18)
    }

    // MARK: Anel neon

    private var neonStyle: some View {
        let neon = Color(red: 0.2, green: 1.0, blue: 0.75)
        return VStack(spacing: compact ? 10 : 16) {
            ZStack {
                Circle()
                    .stroke(neon.opacity(0.15), lineWidth: compact ? 8 : 12)
                Circle()
                    .trim(from: 0, to: fraction)
                    .stroke(neon, style: StrokeStyle(lineWidth: compact ? 8 : 12, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: neon.opacity(0.8), radius: 12)
                    .animation(.linear(duration: 0.25), value: fraction)
                VStack(spacing: 2) {
                    Text(timeText)
                        .appFont(size: compact ? 38 : 58, weight: .bold)
                        .foregroundColor(.white)
                        .monospacedDigit()
                        .shadow(color: neon.opacity(0.7), radius: 8)
                    if !compact {
                        Text(paused ? "PAUSADO" : "DESCANSO")
                            .appFont(.footnote, weight: .bold)
                            .foregroundColor(neon)
                    }
                }
            }
            .frame(width: compact ? 150 : 240, height: compact ? 150 : 240)
            if !compact { nextLabel }
            commonButtons(accent: neon)
        }
        .padding(compact ? 12 : 18)
        .frame(maxWidth: .infinity)
        .background(Color(red: 0.02, green: 0.05, blue: 0.07))
        .cornerRadius(22)
    }

    // MARK: Barra de progresso grande

    private var barraStyle: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(paused ? "Descanso pausado" : "Descanso")
                    .appFont(.headline).foregroundColor(.white.opacity(0.8))
                Spacer()
                Text(timeText)
                    .appFont(size: compact ? 34 : 48, weight: .bold)
                    .foregroundColor(.white)
                    .monospacedDigit()
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.14))
                    Capsule()
                        .fill(LinearGradient(colors: [Theme.accent, Theme.grena],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(width: geo.size.width * CGFloat(fraction))
                        .animation(.linear(duration: 0.25), value: fraction)
                }
            }
            .frame(height: compact ? 22 : 34)
            if !compact { nextLabel }
            commonButtons(accent: Theme.accent)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(Theme.card)
        .cornerRadius(18)
    }

    // MARK: Números gigantes minimalistas

    private var giganteStyle: some View {
        VStack(spacing: 8) {
            Text(timeText)
                .appFont(size: compact ? 64 : 118, weight: .bold)
                .foregroundColor(.white)
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text(paused ? "pausado" : "descanso")
                .appFont(.subheadline)
                .foregroundColor(.white.opacity(0.55))
            if !compact { nextLabel }
            commonButtons(accent: .white)
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(Color.black.opacity(0.55))
        .cornerRadius(18)
    }

    // MARK: Analógico retrô

    private var retroStyle: some View {
        let cream = Color(red: 0.96, green: 0.9, blue: 0.78)
        let size: CGFloat = compact ? 150 : 240
        return VStack(spacing: compact ? 10 : 16) {
            ZStack {
                Circle().fill(Color(red: 0.13, green: 0.1, blue: 0.08))
                Circle().stroke(cream.opacity(0.85), lineWidth: 3)
                ForEach(0..<12, id: \.self) { i in
                    Rectangle()
                        .fill(cream.opacity(i % 3 == 0 ? 0.95 : 0.5))
                        .frame(width: i % 3 == 0 ? 4 : 2, height: i % 3 == 0 ? 16 : 10)
                        .offset(y: -(size / 2 - 16))
                        .rotationEffect(.degrees(Double(i) * 30))
                }
                // Ponteiro: gira conforme o descanso passa.
                Capsule()
                    .fill(Color.orange)
                    .frame(width: 5, height: size * 0.36)
                    .offset(y: -(size * 0.18))
                    .rotationEffect(.degrees((1 - fraction) * 360))
                    .animation(.linear(duration: 0.25), value: fraction)
                Circle().fill(cream).frame(width: 12, height: 12)
                VStack {
                    Spacer()
                    Text(timeText)
                        .appFont(size: compact ? 24 : 34, weight: .bold)
                        .foregroundColor(cream)
                        .monospacedDigit()
                        .padding(.bottom, size * 0.16)
                }
            }
            .frame(width: size, height: size)
            if !compact { nextLabel }
            commonButtons(accent: .orange)
        }
        .padding(compact ? 12 : 18)
        .frame(maxWidth: .infinity)
        .background(Color(red: 0.08, green: 0.06, blue: 0.05))
        .cornerRadius(22)
    }
}
