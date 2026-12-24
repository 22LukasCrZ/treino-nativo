import Foundation

struct ExerciseTemplate: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var sets: Int
    var repMin: Int
    var repMax: Int
    var weight: Double
    var restSeconds: Int
}

struct Workout: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var exercises: [ExerciseTemplate]
}

struct SetLog: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var reps: Int
    var weight: Double
    var done: Bool
}

struct SessionEntry: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var exerciseName: String
    var repMin: Int
    var repMax: Int
    var sets: [SetLog]
}

struct WorkoutSession: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var workoutName: String
    var date: Date
    var durationSeconds: Int
    var entries: [SessionEntry]

    var totalSets: Int {
        entries.reduce(0) { $0 + $1.sets.filter { $0.done }.count }
    }
    var volume: Double {
        entries.reduce(0) { acc, entry in
            acc + entry.sets.filter { $0.done }.reduce(0) { $0 + Double($1.reps) * $1.weight }
        }
    }
}

enum Templates {
    static func ex(_ name: String, _ sets: Int, _ rMin: Int, _ rMax: Int, _ rest: Int) -> ExerciseTemplate {
        ExerciseTemplate(name: name, sets: sets, repMin: rMin, repMax: rMax, weight: 0, restSeconds: rest)
    }

    static var all: [Workout] {
        [
            Workout(name: "Peito e tríceps", exercises: [
                ex("Supino reto", 4, 8, 12, 90),
                ex("Supino inclinado com halteres", 3, 10, 12, 75),
                ex("Crucifixo na máquina", 3, 12, 15, 60),
                ex("Tríceps na polia", 3, 10, 15, 60),
                ex("Tríceps testa", 3, 8, 12, 60)
            ]),
            Workout(name: "Costas e bíceps", exercises: [
                ex("Puxada frontal", 4, 8, 12, 90),
                ex("Remada curvada", 4, 8, 12, 90),
                ex("Remada unilateral", 3, 10, 12, 75),
                ex("Rosca direta", 3, 10, 12, 60),
                ex("Rosca martelo", 3, 10, 15, 60)
            ]),
            Workout(name: "Pernas", exercises: [
                ex("Agachamento", 4, 6, 10, 120),
                ex("Leg press", 4, 10, 15, 90),
                ex("Cadeira extensora", 3, 12, 15, 60),
                ex("Mesa flexora", 3, 10, 15, 60),
                ex("Panturrilha em pé", 4, 12, 20, 45)
            ]),
            Workout(name: "Ombros e braços", exercises: [
                ex("Desenvolvimento com halteres", 4, 8, 12, 90),
                ex("Elevação lateral", 4, 12, 15, 60),
                ex("Elevação frontal", 3, 10, 15, 60),
                ex("Rosca alternada", 3, 10, 12, 60),
                ex("Tríceps corda", 3, 10, 15, 60)
            ])
        ]
    }
}

enum PersonalPhrases {
    static let restOver: [String] = [
        "Descanso acabou, Lucas! Volta pra barra, sem migué.",
        "Bora, monstro! Acabou o descanso, próxima série agora.",
        "Chega de moleza, guerreiro. Respira e ataca a próxima série.",
        "Tempo esgotado, Lucas. Shape não se constrói sentado."
    ]
    static let setDone: [String] = [
        "Boa, monstro! Série no bolso.",
        "Isso aí, guerreiro. Sem roubar na repetição.",
        "Série feita. Descansa, mas não dorme.",
        "Padrão, Lucas. Técnica primeiro, carga é consequência."
    ]
    static let workoutDone: [String] = [
        "Treino fechado, monstro! Hoje você venceu a preguiça.",
        "Acabou, guerreiro. Come, dorme e volta mais forte.",
        "Missão cumprida, Lucas. Sem mimimi, só resultado."
    ]
    static func pick(_ list: [String]) -> String {
        list.randomElement() ?? list.first ?? ""
    }
}
