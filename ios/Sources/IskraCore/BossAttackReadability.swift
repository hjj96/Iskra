public struct BossActionCue: Equatable, Sendable {
    public let title: String
    public let hint: String
    public let stage: BossPoseStage
    public let beat: Int?
    public let beatCount: Int
    public let usesRailSound: Bool
    public var usesHiveBaySound = false
    public var usesMatriarchLeapSound = false
    public var usesDockkeeperShutterSound = false
    public var usesReaperRoutineSound = false
    public var usesWardenPulseSound = false
    public var usesTunnelEaterLungeSound = false
    public var suppressesHiveCoreWindAndFireSound = false
    public var twinWeapon: WorkshopTwinWeapon? = nil
}

enum BossAttackReadability {
    static func instruction(on map: MapID, boss: BossID, beat: Int, marks: [SignatureMark],
                            tethered: Bool, sweeping: Bool, rustMove: RustBossMove? = nil,
                            raidLeaderAlive: Bool = false) -> (title: String?, hint: String) {
        switch rustMove {
        case .shutters: return ("Сборочные створки", "Уйдите в просвет и следите за следующей створкой")
        case .pulseVolley: return ("Серия разрядов", "Шагните поперёк текущей полосы и проверьте следующий прицел")
        case .hiveSpiral: return ("Спираль", "Держитесь в просветах между цепочками снарядов")
        case .hiveBays: return ("Люки раскрываются", map == .orbit ? "Уходите между отмеченными выходами" : "Подготовьтесь к вылету микродронов")
        case .hiveRing: return ("Окружение", "Прорывайтесь через свободный промежуток")
        case .hiveVolley: return ("Круговой залп", "Держите дистанцию и пропускайте снаряды по бокам")
        case .hiveCharge: return ("Таран Улья", "Шагните поперёк полосы и приготовьтесь к круговому залпу")
        default: break
        }
        return switch (map, boss) {
        case (.rust, .dockkeeper): (nil, "Шагните поперёк полосы гарпуна")
        case (.rust, .warden): (nil, "Сойдите с полосы и обойдите раскалённый шов")
        case (.rust, .serpent): (nil, "Уйдите внутрь кольца или за внешний край")
        case (.rust, .hive): (nil, "Займите бирюзовую ячейку")

        case (.cryo, .serpent):
            switch beat {
            case 1: ("Удар по средней полосе", "Выйдите из центра перед ударом")
            case 2: ("Треск льда", "Покиньте круг до удара")
            default: (nil, "Уйдите в просвет между ледяными полосами")
            }
        case (.cryo, .hammer):
            marks.contains { if case .circle = $0.shape { true } else { false } }
                ? ("Удар об лёд", "Отойдите от корпуса перед ударом")
                : (nil, "Шагните поперёк колеи и обойдите ледяной след")
        case (.cryo, .warden): (nil, "Уйдите с полосы и стреляйте во фланг")
        case (.cryo, .sluice):
            beat == 0 ? (nil, "Не подходите к воронкам по краям")
                : ("Сухой островок", "Перейдите на отмеченный островок до импульса")
        case (.cryo, .arachna):
            marks.contains { $0.egg != nil }
                ? (nil, "Разбейте кладки до удара")
                : ("Удар матки", "Выйдите из круга перед ударом")

        case (.neon, .dockkeeper):
            switch beat {
            case 1: ("Поперечный импульс", "Шагните вдоль путей")
            case 2: ("Ток на среднем пути", "Шагните с оси в просвет между рельсами")
            default: (nil, "Держитесь между рельсами или снаружи")
            }
        case (.neon, .serpent):
            beat > 0 ? ("Косые разряды", "Уйдите в просвет между линиями")
                : (nil, "Шагните поперёк луча")
        case (.neon, .arachna):
            beat == 0 ? (nil, "Обойдите метки будущей паутины")
                : ("Удар в центр", "Покиньте круг через свободный угол")
        case (.neon, .warden):
            if marks.contains(where: { $0.reinforcement != nil }) {
                ("Вызов стрелков", "Сбейте стрелков до конца залпа")
            } else if marks.contains(where: { if case .lane = $0.shape { true } else { false } }) {
                ("Прицел Стража", "Уклонитесь поперёк луча")
            } else {
                ("Сброс Стража", "Смените дистанцию до Стража")
            }
        case (.neon, .reaper):
            if beat == 0 { (nil, "Смените дистанцию или парируйте рывком в момент удара") }
            else if marks.contains(where: { if case .circle = $0.shape { true } else { false } }) {
                ("Отложенный срез", "Обойдите отмеченный круг")
            } else {
                ("Внутренний взмах", "Оставайтесь за ближним кольцом")
            }

        case (.orbit, .hive):
            beat == 0 ? (nil, "Останьтесь в проходе между полосами")
                : ("Вылет дронов", raidLeaderAlive ? "Сбейте ведущую тарелку, чтобы рассеять звено" : "Уходите между отмеченными выходами")
        case (.orbit, .arachna):
            beat == 0 ? (nil, "Поле тянет к центру. Выходите вбок")
                : ("Сжатие ядра", "Выйдите из малого круга")
        case (.orbit, .dockkeeper):
            beat == 0 ? (nil, "Держитесь центрального прохода")
                : ("Центральная створка", "Перейдите на свободную сторону")
        case (.orbit, .reaper):
            beat == 0 ? (nil, "Шагните поперёк курса")
                : ("Обратный пролёт", "Шагните поперёк новой полосы")
        case (.orbit, .warden):
            switch beat {
            case 0: ("Порт энергии", "Выйдите из круга, чтобы сохранить заряд овердрайва")
            case 1: ("Порт привода", "Уклонитесь поперёк полосы, чтобы сохранить скорость")
            default: ("Порт импульса", "Выйдите за дугу, чтобы сохранить заряд рывка")
            }

        case (.hive, .arachna):
            if tethered { ("Робот на нити", "Разорвите нить рывком") }
            else if beat == 0 { (nil, "Покиньте круг, чтобы нить не зацепилась") }
            else { ("Удар лап", "Держитесь вне отмеченных кругов") }
        case (.hive, .serpent):
            beat == 0 ? ("Подземный ход", "Сойдите с отмеченной полосы")
                : ("Выход у кристаллов", "Выйдите из круга до удара")
        case (.hive, .hive): (nil, "Заведите Рой в круг и выйдите до импульса")
        case (.hive, .reaper):
            beat == 0 ? ("Прицел Клинка", "Метка движется с упреждением")
                : ("Линия зафиксирована", "Смените курс и уйдите поперёк линии")
        case (.hive, .core):
            if sweeping { ("Спираль реактора", "Двигайтесь в просвете между лучами") }
            else if marks.contains(where: { $0.sourceUnit != nil }) { ("Лучи узлов", "Сбейте узел, чтобы сорвать его луч") }
            else { (nil, "Уходите между лучами") }
        default: (nil, "Уйдите с отмеченного участка")
        }
    }
}
