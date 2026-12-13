import Foundation
import IskraCore
import Security
import SwiftUI

struct GalleryEndpoint {
    static let rulesVersion = 1
    let base: URL

    static var configured: Self? {
        #if DEBUG
        let override = ProcessInfo.processInfo.environment["ISKRA_GALLERY_URL"]
        #else
        let override: String? = nil
        #endif
        let setting = override ?? Bundle.main.object(forInfoDictionaryKey: "IskraGalleryURL") as? String
        guard let setting, let url = URL(string: setting), url.scheme == "https", url.host != nil,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil else { return nil }
        return Self(base: url)
    }

    static func publicationID(from url: URL) -> String? {
        guard url.scheme == "iskra", url.host == "build", url.query == nil, url.fragment == nil else { return nil }
        let id = url.lastPathComponent
        guard url.path == "/" + id,
              id.utf8.count == 32, id.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        return id
    }

    struct Pilot: Identifiable, Codable, Equatable {
        let id: String
        let name: String
    }

    struct Publication: Identifiable, Decodable {
        let id: String
        let name: String
        let author: Pilot
        let code: String
        let score: Int
        let voted: Bool
    }

    struct Page: Decodable {
        let profile: Pilot?
        let builds: [Publication]
        let nextOffset: Int?
    }

    struct ProfileReceipt: Decodable {
        let profile: Pilot
        let token: String?
    }

    struct BuildReceipt: Decodable { let build: Publication }
    struct Acknowledgement: Decodable {}

    struct Failure: LocalizedError {
        let status: Int
        let code: String?

        init(status: Int, code: String? = nil) {
            self.status = status
            self.code = code
        }

        var errorDescription: String? {
            switch code {
            case "invalid_name": return "Укажите имя от 1 до 64 символов."
            case "name_moderation": return "В названии есть слова, запрещённые правилами галереи."
            case "rules_required": return "Обновите игру, чтобы принять действующие правила галереи."
            case "report_limit": return "Вы достигли дневного лимита жалоб."
            case "profile_suspended": return "Профиль ограничен. Обратитесь в поддержку."
            default: break
            }
            return switch status {
            case 401: "Сессия профиля недоступна."
            case 404: "Эта сборка больше недоступна."
            case 409: "Действие недоступно для этой сборки или профиля."
            case 429: "Слишком много запросов. Попробуйте чуть позже."
            default: "Галерея не смогла обработать запрос. Попробуйте ещё раз."
            }
        }
    }

    func url(for id: String) -> URL { base.appendingPathComponent("b").appendingPathComponent(id) }

    func page(_ path: String) -> URL { base.appendingPathComponent(path) }

    func request<Response: Decodable>(_ segments: [String], method: String = "GET", token: String? = nil,
                                      query: [URLQueryItem] = [], body: [String: Any]? = nil) async throws -> Response {
        let endpoint = (["v1"] + segments).reduce(base) { $0.appendingPathComponent($1) }
        guard var address = URLComponents(url: endpoint, resolvingAgainstBaseURL: false) else { throw Failure(status: 0) }
        if !query.isEmpty { address.queryItems = query }
        guard let url = address.url else { throw Failure(status: 0) }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let code = (try? JSONDecoder().decode([String: String].self, from: data))?["error"]
            throw Failure(status: status, code: code)
        }
        return try JSONDecoder().decode(Response.self, from: status == 204 ? Data("{}".utf8) : data)
    }

    private var credential: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "iskra.gallery",
         kSecAttrAccount as String: base.absoluteString]
    }

    func token() -> String? {
        var query = credential
        query[kSecReturnData as String] = true
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func saveToken(_ value: String) throws {
        let data = Data(value.utf8)
        let update = [kSecValueData as String: data]
        let status = SecItemUpdate(credential as CFDictionary, update as CFDictionary)
        if status == errSecSuccess { return }
        if status == errSecItemNotFound {
            var query = credential
            query[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            query[kSecValueData as String] = data
            if SecItemAdd(query as CFDictionary, nil) == errSecSuccess { return }
        }
        throw Failure(status: 0)
    }

    func clearToken() { SecItemDelete(credential as CFDictionary) }
}

struct IskraGalleryView: View {
    let endpoint: GalleryEndpoint
    let suggestedBuild: WorkshopBlueprint?
    let openingID: String?
    let replacesDraft: Bool
    let openDraft: (WorkshopBlueprint) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var token: String?
    @State private var pilot: GalleryEndpoint.Pilot?
    @State private var author: GalleryEndpoint.Pilot?
    @State private var publications: [GalleryEndpoint.Publication] = []
    @State private var nextOffset: Int?
    @State private var error: String?
    @State private var status: String?
    @State private var sortedByScore = true
    @State private var busy = false
    @State private var publisherIntent: PublisherIntent?
    @State private var acceptsRules = false
    @State private var pilotName = ""
    @State private var buildName = ""
    @State private var asksToDeleteProfile = false
    @State private var pickedBlueprint: WorkshopBlueprint?
    @State private var confirmsDraft = false

    private enum PublisherIntent: String, Identifiable {
        case profile, publication
        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if let author {
                        Button("Все сборки") { run { self.author = nil; try await load() } }
                    } else {
                        Picker("Порядок", selection: $sortedByScore) {
                            Text("Популярные").tag(true)
                            Text("Новые").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .disabled(busy)
                        .onChange(of: sortedByScore) { _, _ in run { try await load() } }
                    }
                    if let pilot {
                        Button("Мой профиль · \(pilot.name)") { see(pilot) }
                    } else {
                        Button("Создать профиль") { openPublisher(.profile) }
                    }
                    if let suggestedBuild {
                        Button("Опубликовать сборку") {
                            buildName = suggestedBuild.name
                            openPublisher(.publication)
                        }
                        .fontWeight(.semibold)
                    }
                }
                if let error { Text(error).foregroundStyle(.orange) }
                if let status { Text(status).foregroundStyle(.secondary) }
                if busy { ProgressView() }
                Section(author?.name ?? "Сборки игроков") {
                    if publications.isEmpty && !busy { Text("Пока нет сборок").foregroundStyle(.secondary) }
                    ForEach(publications) { publication in publicationRow(publication) }
                    if let nextOffset {
                        Button("Показать ещё") { run { try await load(offset: nextOffset) } }
                    }
                }
                Section {
                    Link("Поддержка", destination: endpoint.page("support"))
                    Link("Правила галереи", destination: endpoint.page("rules"))
                    Link("Конфиденциальность", destination: endpoint.page("privacy"))
                }
            }
            .navigationTitle("Галерея")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Готово") { dismiss() } }
                if pilot != nil {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            Button("Удалить профиль и публикации", role: .destructive) { asksToDeleteProfile = true }
                        } label: {
                            Image(systemName: "person.crop.circle")
                                .accessibilityLabel("Профиль галереи")
                        }
                    }
                }
            }
            .refreshable { await perform { try await load() } }
            .task(id: openingID) {
                token = endpoint.token()
                await perform {
                    if let token {
                        do {
                            let receipt: GalleryEndpoint.ProfileReceipt = try await endpoint.request(["me"], token: token)
                            pilot = receipt.profile
                        } catch let failure as GalleryEndpoint.Failure where failure.status == 401 {
                            endpoint.clearToken()
                            self.token = nil
                        }
                    }
                    if let openingID {
                        let receipt: GalleryEndpoint.BuildReceipt = try await endpoint.request(["builds", openingID], token: token)
                        publications = [receipt.build]
                    } else {
                        try await load()
                    }
                }
            }
            .sheet(item: $publisherIntent) { intent in publisher(intent) }
            .confirmationDialog("Заменить текущую примерку?", isPresented: $confirmsDraft, titleVisibility: .visible) {
                Button("Открыть новую сборку") {
                    if let pickedBlueprint { showDraft(pickedBlueprint) }
                    self.pickedBlueprint = nil
                }
                Button("Отмена", role: .cancel) { pickedBlueprint = nil }
            }
            .confirmationDialog("Удалить профиль?", isPresented: $asksToDeleteProfile, titleVisibility: .visible) {
                Button("Удалить профиль и публикации", role: .destructive) {
                    run {
                        let _: GalleryEndpoint.Acknowledgement = try await endpoint.request(["me"], method: "DELETE", token: token)
                        endpoint.clearToken()
                        pilot = nil
                        token = nil
                        author = nil
                        try await load()
                    }
                }
            } message: {
                Text("Публикации исчезнут из галереи. Локальные чертежи сохранятся.")
            }
        }
    }

    private func publicationRow(_ build: GalleryEndpoint.Publication) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(build.name).font(.headline)
            Button(build.author.name) { see(build.author) }
                .font(.caption)
                .disabled(busy)
            HStack {
                Button {
                    do {
                        let blueprint = try WorkshopBlueprintExchange.decode(build.code)
                        let named = WorkshopBlueprint(name: build.name, robot: blueprint.robot,
                                                       loadout: blueprint.loadout, chassis: blueprint.chassis) ?? blueprint
                        if replacesDraft {
                            pickedBlueprint = named
                            confirmsDraft = true
                        } else {
                            showDraft(named)
                        }
                    } catch { self.error = error.localizedDescription }
                } label: {
                    Label("Примерить", systemImage: "wrench.and.screwdriver")
                }
                Spacer()
                Button {
                    guard token != nil else { openPublisher(.profile); return }
                    run {
                        let receipt: GalleryEndpoint.BuildReceipt = try await endpoint.request(
                            ["builds", build.id, "vote"], method: "PUT", token: token, body: ["liked": !build.voted])
                        if let index = publications.firstIndex(where: { $0.id == build.id }) { publications[index] = receipt.build }
                    }
                } label: {
                    Label(build.score.formatted(), systemImage: build.voted ? "hand.thumbsup.fill" : "hand.thumbsup")
                        .accessibilityLabel("Голоса \(build.score)")
                }
                .disabled(pilot?.id == build.author.id || busy)
                Menu {
                    ShareLink(item: endpoint.url(for: build.id))
                    if pilot?.id == build.author.id {
                        Button("Снять публикацию", role: .destructive) {
                            run {
                                let _: GalleryEndpoint.Acknowledgement = try await endpoint.request(
                                    ["builds", build.id], method: "DELETE", token: token)
                                publications.removeAll { $0.id == build.id }
                            }
                        }
                    } else {
                        Button("Пожаловаться") {
                            guard token != nil else { openPublisher(.profile); return }
                            run {
                                let _: GalleryEndpoint.Acknowledgement = try await endpoint.request(
                                    ["builds", build.id, "report"], method: "POST", token: token, body: [:])
                                status = "Жалоба отправлена."
                            }
                        }
                        Button("Скрыть автора") {
                            guard token != nil else { openPublisher(.profile); return }
                            run {
                                let _: GalleryEndpoint.Acknowledgement = try await endpoint.request(
                                    ["profile", build.author.id, "block"], method: "PUT", token: token, body: ["blocked": true])
                                if author?.id == build.author.id { author = nil }
                                try await load()
                            }
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis.circle").accessibilityLabel("Действия со сборкой")
                }
            }
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 4)
    }

    private func openPublisher(_ intent: PublisherIntent) {
        acceptsRules = false
        error = nil
        publisherIntent = intent
    }

    private func publisher(_ intent: PublisherIntent) -> some View {
        NavigationStack {
            Form {
                if pilot == nil {
                    TextField("Публичное имя пилота", text: $pilotName)
                    Text("Имя будет видно в профиле и рядом с опубликованными сборками.").font(.footnote)
                    Link("Правила галереи", destination: endpoint.page("rules"))
                    Link("Конфиденциальность", destination: endpoint.page("privacy"))
                    Toggle("Я принимаю правила", isOn: $acceptsRules)
                }
                if intent == .publication {
                    TextField("Название сборки", text: $buildName)
                }
                if let error { Text(error).foregroundStyle(.orange) }
                Button(intent == .profile ? "Создать профиль" : "Опубликовать") {
                    run {
                        if pilot == nil {
                            let result: GalleryEndpoint.ProfileReceipt = try await endpoint.request(
                                ["profile"], method: "POST",
                                body: ["name": pilotName, "rulesVersion": GalleryEndpoint.rulesVersion])
                            guard let credential = result.token else { throw GalleryEndpoint.Failure(status: 0) }
                            try endpoint.saveToken(credential)
                            token = credential
                            pilot = result.profile
                        }
                        if intent == .publication, let suggestedBuild {
                            let code = try WorkshopBlueprintExchange.code(robot: suggestedBuild.robot,
                                                                           loadout: suggestedBuild.loadout, chassis: suggestedBuild.chassis)
                            let _: GalleryEndpoint.BuildReceipt = try await endpoint.request(
                                ["builds"], method: "POST", token: token, body: ["name": buildName, "code": code])
                            author = pilot
                        }
                        publisherIntent = nil
                        try await load()
                    }
                }
                .disabled(busy
                          || pilot == nil && (!acceptsRules || pilotName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                          || intent == .publication && buildName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .navigationTitle("Галерея")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { publisherIntent = nil }.disabled(busy) }
            }
        }
    }

    private func see(_ pilot: GalleryEndpoint.Pilot) {
        run {
            author = pilot
            try await load()
        }
    }

    private func showDraft(_ build: WorkshopBlueprint) {
        openDraft(build)
        dismiss()
    }

    private func load(offset: Int = 0) async throws {
        let route = author.map { ["profile", $0.id] } ?? ["builds"]
        var query = [URLQueryItem(name: "offset", value: String(offset))]
        if author == nil { query.append(.init(name: "sort", value: sortedByScore ? "top" : "new")) }
        let page: GalleryEndpoint.Page = try await endpoint.request(route, token: token, query: query)
        if offset == 0 { publications = page.builds }
        else {
            let current = Set(publications.map(\.id))
            publications.append(contentsOf: page.builds.filter { !current.contains($0.id) })
        }
        nextOffset = page.nextOffset
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        Task { await perform(work) }
    }

    @MainActor
    private func perform(_ work: @MainActor () async throws -> Void) async {
        guard !busy else { return }
        busy = true
        error = nil
        status = nil
        defer { busy = false }
        do { try await work() }
        catch is CancellationError {}
        catch { self.error = error.localizedDescription }
    }
}
