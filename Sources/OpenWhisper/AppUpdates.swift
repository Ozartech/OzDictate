import Combine
import Foundation
import Sparkle

@MainActor
final class AppUpdates: ObservableObject {
    @Published private(set) var canCheck = false
    @Published var checksAutomatically: Bool {
        didSet { controller.updater.automaticallyChecksForUpdates = checksAutomatically }
    }

    private let controller: SPUStandardUpdaterController
    private var checkAvailability: AnyCancellable?

    static func configured() -> AppUpdates? {
        guard Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil else { return nil }
        return AppUpdates()
    }

    private init() {
        controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: nil, userDriverDelegate: nil)
        checksAutomatically = controller.updater.automaticallyChecksForUpdates
        checkAvailability = controller.updater.publisher(for: \.canCheckForUpdates)
            .receive(on: RunLoop.main)
            .sink { [weak self] available in self?.canCheck = available }
    }

    func start() {
        controller.startUpdater()
    }

    func check() {
        guard canCheck else { return }
        controller.checkForUpdates(nil)
    }
}
