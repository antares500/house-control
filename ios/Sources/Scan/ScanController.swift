#if ROOM_SCAN
import SwiftUI
import ARKit
import RoomPlan
import OSLog
import HouseCore

/// Un escaneo LiDAR de una casa, habitación a habitación, en una sesión AR, para que cada habitación y cada lámpara
/// apuntada comparta un mundo. RoomPlan dibuja el contorno en vivo; las chinchetas de los dispositivos
/// etiquetados son una capa propia (`ScanOverlayView`). Cada habitación terminada se procesa en
/// segundo plano mientras se escanea la siguiente, luego se reduce a números simples
/// (`RoomScan`), para que la memoria se mantenga plana haya las habitaciones que haya.
@MainActor
@Observable
final class ScanController {
    enum Phase: Equatable {
        case scanning
        /// Se están procesando las últimas habitaciones y dibujando el plano.
        case building
        case review
        case failed(String)
    }

    struct Note: Equatable, Identifiable {
        let id = UUID()
        var symbol: String
        var text: String
    }

    let homeName: String
    private(set) var phase: Phase = .scanning
    /// Habitaciones terminadas y procesadas.
    private(set) var roomsDone = 0
    /// True mientras RoomPlan captura una habitación.
    private(set) var capturing = false
    /// Entre dos habitaciones: la última se está entregando y la siguiente empieza sola.
    private(set) var switching = false
    /// La captura se detuvo sola (la app salió de pantalla, se perdió el seguimiento):
    /// un botón sigue con una habitación nueva.
    private(set) var interrupted: String?
    private(set) var tags: [RoomScan.Tag] = []
    private(set) var note: Note?
    private(set) var hot = false
    /// La etiqueta cuyo dispositivo se está eligiendo.
    var picking: RoomScan.Tag?
    /// El plano hecho desde el escaneo, una vez que `phase` es `.review`.
    private(set) var plan: [String: Any]?
    let catalog = DeviceCatalog()

    @ObservationIgnored let session = ARSession()
    @ObservationIgnored private var captureView: RoomCaptureView?
    @ObservationIgnored private let delegate = CaptureDelegate()
    @ObservationIgnored private(set) weak var overlay: ScanOverlayView?
    @ObservationIgnored private var rooms: [RoomScan.Room] = []
    @ObservationIgnored private var processing = 0
    @ObservationIgnored private var finishing = false
    @ObservationIgnored private var noteTask: Task<Void, Never>?
    @ObservationIgnored private var thermal: NSObjectProtocol?
    @ObservationIgnored private let saveURL: URL?
    nonisolated private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "HouseControl", category: "scan")

    static var isSupported: Bool { RoomCaptureSession.isSupported || previewing }

    /// HOUSE_SCAN_PREVIEW=1 en una compilación de depuración: la pantalla de escaneo sin cámara (el
    /// simulador no tiene), para mirar sus controles y el selector de dispositivos.
    static var previewing: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["HOUSE_SCAN_PREVIEW"] == "1" && !RoomCaptureSession.isSupported
        #else
        false
        #endif
    }

    /// `saveURL`: dónde se guarda el escaneo en bruto, para poder hacer un plano desde él otra vez.
    init(homeName: String, saveURL: URL?) {
        self.homeName = homeName
        self.saveURL = saveURL
        delegate.onData = { [weak self] data, error in self?.received(data, error: error) }
    }

    /// Un escaneo leído de un archivo (`HOUSE_SCAN_FIXTURE`): directo a su revisión.
    init(homeName: String, replaying scan: RoomScan) {
        self.homeName = homeName
        saveURL = nil
        rooms = scan.rooms
        tags = scan.tags
        roomsDone = scan.rooms.count
        makePlan()
    }

    // MARK: - Captura

    /// La vista en la que RoomPlan dibuja la cámara y el contorno, con las chinchetas encima.
    func makeView() -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        guard RoomCaptureSession.isSupported else {
            if Self.previewing {
                let overlay = ScanOverlayView(session: session)
                overlay.frame = container.bounds
                overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                container.addSubview(overlay)
                self.overlay = overlay
            }
            return container
        }
        let capture = RoomCaptureView(frame: .zero, arSession: session)
        capture.delegate = delegate
        capture.translatesAutoresizingMaskIntoConstraints = false
        let overlay = ScanOverlayView(session: session)
        overlay.translatesAutoresizingMaskIntoConstraints = false
        overlay.onTap = { [weak self] point in self?.tag(at: point) }
        overlay.onChoose = { [weak self] id in self?.choose(id) }
        overlay.onRemove = { [weak self] id in self?.remove(id) }
        container.addSubview(capture)
        container.addSubview(overlay)
        for view in [capture, overlay] {
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
                view.topAnchor.constraint(equalTo: container.topAnchor),
                view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            ])
        }
        captureView = capture
        self.overlay = overlay
        overlay.show(tags)
        return container
    }

    func start() {
        if Self.previewing {
            capturing = true
            return
        }
        guard Self.isSupported, phase == .scanning, !capturing, let captureView else { return }
        var configuration = RoomCaptureSession.Configuration()
        configuration.isCoachingEnabled = true
        captureView.captureSession.run(configuration: configuration)
        capturing = true
        interrupted = nil
        UIApplication.shared.isIdleTimerDisabled = true
        if thermal == nil {
            thermal = NotificationCenter.default.addObserver(forName: ProcessInfo.thermalStateDidChangeNotification,
                                                             object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.thermalChanged() }
            }
            thermalChanged()
        }
    }

    /// Termina esta habitación y empieza la siguiente en la misma sesión, para que queden alineadas.
    func nextRoom() {
        if Self.previewing {
            roomsDone += 1
            show("checkmark.circle.fill", String(localized: "Room \(roomsDone) saved · scan the next one", comment: "Escaneo: tras terminar una habitación; el marcador es su número"))
            return
        }
        guard capturing, !switching else { return }
        switching = true
        capturing = false
        captureView?.captureSession.stop(pauseARSession: false)
        Haptics.shared.play("medium")
    }

    /// Sigue después de que la captura se detuviera sola.
    func resume() {
        interrupted = nil
        start()
    }

    /// Termina el escaneo: se procesa la última habitación, luego se dibuja el plano.
    func finish() {
        guard phase == .scanning else { return }
        finishing = true
        phase = .building
        Haptics.shared.play("success")
        if capturing {
            capturing = false
            captureView?.captureSession.stop()
        } else if !switching, processing == 0 {
            makePlan()
        }
        // Una captura que nunca responde no debe dejar la pantalla girando.
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 25_000_000_000)
            guard let self, self.phase == .building, self.plan == nil else { return }
            self.processing = 0
            self.makePlan()
        }
    }

    /// Sale del escaneo: la cámara y la sesión se detienen.
    func close() {
        if capturing { captureView?.captureSession.stop() }
        capturing = false
        session.pause()
        overlay?.stop()
        UIApplication.shared.isIdleTimerDisabled = false
        if let thermal { NotificationCenter.default.removeObserver(thermal) }
        thermal = nil
    }

    /// La captura de una habitación terminó: por «Siguiente habitación», por «Hecho», o sola.
    private func received(_ data: CapturedRoomData, error: Error?) {
        if let error { Self.log.error("captura terminada: \(error.localizedDescription, privacy: .public)") }
        let wasSwitching = switching
        switching = false
        capturing = false
        process(data)
        if finishing { return }
        if wasSwitching {
            show("checkmark.circle.fill", String(localized: "Room \(rooms.count + processing) saved · scan the next one", comment: "Escaneo: tras terminar una habitación; el marcador es su número"))
            // La siguiente habitación empieza una vez que esta ha soltado la sesión.
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 350_000_000)
                self?.start()
            }
        } else {
            interrupted = Self.message(for: error)
            Haptics.shared.play("error")
        }
    }

    private func process(_ data: CapturedRoomData) {
        processing += 1
        Task { [weak self] in
            let room = await Self.build(data)
            guard let self else { return }
            self.processing -= 1
            if let room, !room.walls.isEmpty {
                self.rooms.append(room)
                self.roomsDone = self.rooms.count
            } else if !self.finishing {
                self.show("exclamationmark.triangle.fill", String(localized: "Too little of that room was seen to use it", comment: "Escaneo: una habitación no se pudo usar"))
            }
            if self.finishing, self.processing == 0, self.phase == .building, self.plan == nil { self.makePlan() }
        }
    }

    /// La limpieza propia de RoomPlan de una habitación (esquinas rectas, muebles ordenados), fuera del hilo principal.
    nonisolated private static func build(_ data: CapturedRoomData) async -> RoomScan.Room? {
        do {
            let room = try await RoomBuilder(options: [.beautifyObjects]).capturedRoom(from: data)
            return RoomScan.Room(room)
        } catch {
            log.error("habitación no construida: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    private func makePlan() {
        let scan = RoomScan(rooms: rooms, tags: tags)
        if let saveURL, let data = try? JSONEncoder().encode(scan) { try? data.write(to: saveURL, options: .atomic) }
        guard let plan = ScanLayout.plan(from: scan, name: homeName) else {
            phase = .failed(rooms.isEmpty
                ? String(localized: "No room was scanned far enough to draw. Walk along every wall of the room, pointing the camera at it, then tap Done.", comment: "Escaneo: Hecho es el botón de la pantalla de escaneo")
                : String(localized: "The rooms scanned are too small to draw. Scan each room wall to wall."))
            return
        }
        self.plan = plan
        phase = .review
        close()
    }

    private static func message(for error: Error?) -> String {
        switch error as? RoomCaptureSession.CaptureError {
        case .worldTrackingFailure: String(localized: "The camera lost track of the room.")
        case .deviceTooHot: Device.isPad ? String(localized: "The iPad got too warm to scan. Let it cool down a little.")
            : String(localized: "The iPhone got too warm to scan. Let it cool down a little.")
        case .exceedSceneSizeLimit: String(localized: "This room is as big as one scan can be. Tap Done, or carry on with the next room.", comment: "Escaneo: Hecho es el botón de la pantalla de escaneo")
        default: String(localized: "Scanning paused.")
        }
    }

    private func thermalChanged() {
        let state = ProcessInfo.processInfo.thermalState
        hot = state == .serious || state == .critical
        // Mejor una casa terminada que un escaneo que el sistema detiene a medias.
        if state == .critical, phase == .scanning, !rooms.isEmpty || capturing {
            show("thermometer.high", Device.isPad ? String(localized: "The iPad is too warm: finishing the scan")
                                                  : String(localized: "The iPhone is too warm: finishing the scan"))
            finish()
        }
    }

    // MARK: - Dispositivos

    /// Pone una chincheta a un dispositivo donde el punto de pantalla (el centro, por defecto) se encuentra con la habitación. Su tipo
    /// se adivina por dónde está: alto en una pared es un aire acondicionado, cualquier otra cosa una lámpara.
    func tag(at point: CGPoint? = nil) {
        if Self.previewing {
            let tag = RoomScan.Tag(kind: "light", name: Self.genericName("light"), position: RoomScan.Point(x: 0, y: 0, z: -1))
            tags.append(tag)
            picking = tag
            return
        }
        guard phase == .scanning, capturing || switching, let overlay, let frame = session.currentFrame else {
            if phase == .scanning { show("hand.point.up.left.fill", String(localized: "Start scanning first", comment: "Escaneo: poner chincheta a un dispositivo antes de que el escaneo haya empezado")) }
            return
        }
        let size = overlay.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        let target = point ?? CGPoint(x: size.width / 2, y: size.height / 2)
        let camera = frame.camera.transform.columns.3
        var position: simd_float3
        var kind = "light"
        let normalized = CGPoint(x: target.x / size.width, y: target.y / size.height)
        let image = normalized.applying(frame.displayTransform(for: .portrait, viewportSize: size).inverted())
        let query = frame.raycastQuery(from: image, allowing: .estimatedPlane, alignment: .any)
        if let hit = session.raycast(query).first {
            let t = hit.worldTransform
            position = simd_float3(t.columns.3.x, t.columns.3.y, t.columns.3.z)
            let normal = simd_float3(t.columns.1.x, t.columns.1.y, t.columns.1.z)
            if abs(normal.y) < 0.5, position.y > camera.y + 0.35 { kind = "ac" }
        } else {
            // Nada que acertar (una superficie desnuda, oscura o lejana): metro y medio por delante.
            let forward = -simd_float3(frame.camera.transform.columns.2.x, frame.camera.transform.columns.2.y,
                                       frame.camera.transform.columns.2.z)
            position = simd_float3(camera.x, camera.y, camera.z) + simd_normalize(forward) * 1.5
        }
        let tag = RoomScan.Tag(kind: kind, name: Self.genericName(kind), position: RoomScan.Point(position))
        tags.append(tag)
        overlay.show(tags)
        Haptics.shared.play("medium")
        picking = tag
    }

    /// El nombre que recibe un dispositivo con chincheta hasta que se enlaza (va al plano como su nombre).
    static func genericName(_ kind: String) -> String {
        kind == "ac" ? String(localized: "Air conditioner", comment: "Nombre de un aire acondicionado con chincheta durante un escaneo, hasta que se enlaza")
            : String(localized: "Lamp", comment: "Nombre de una lámpara con chincheta durante un escaneo, hasta que se enlaza")
    }

    /// Fija qué es una chincheta: un dispositivo real, o una lámpara o aire acondicionado por enlazar luego.
    func assign(_ id: String, kind: String, device: RealDevice?) {
        guard let i = tags.firstIndex(where: { $0.id == id }) else { return }
        tags[i].kind = device?.kind ?? kind
        tags[i].name = device?.name ?? Self.genericName(kind)
        tags[i].device = device.flatMap { RoomScan.Device($0.raw) }
        overlay?.show(tags)
        Haptics.shared.play("success")
    }

    func remove(_ id: String) {
        tags.removeAll { $0.id == id }
        if picking?.id == id { picking = nil }
        overlay?.show(tags)
        Haptics.shared.play("light")
    }

    private func choose(_ id: String) {
        picking = tags.first { $0.id == id }
    }

    /// Dispositivos reales ya dados a una chincheta, para que la lista pueda decirlo.
    var taggedDevices: [PlanEditor.DeviceRef: String] {
        var out: [PlanEditor.DeviceRef: String] = [:]
        for tag in tags { if let d = tag.device { out[.init(service: d.service, id: d.id)] = tag.name } }
        return out
    }

    // MARK: - Notas

    func show(_ symbol: String, _ text: String) {
        noteTask?.cancel()
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { note = Note(symbol: symbol, text: text) }
        noteTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.25)) { self?.note = nil }
        }
    }
}

/// RoomCaptureView quiere un delegado NSCoding; este solo pasa la habitación capturada.
/// Devolver false mantiene lejos la pantalla de resultado propia de RoomPlan: las habitaciones van a nuestra revisión.
@objc(HouseScanCaptureDelegate)
final class CaptureDelegate: NSObject, RoomCaptureViewDelegate {
    var onData: (@MainActor (CapturedRoomData, Error?) -> Void)?

    override init() { super.init() }
    required init?(coder: NSCoder) { nil }
    func encode(with coder: NSCoder) {}

    func captureView(shouldPresent roomDataForProcessing: CapturedRoomData, error: Error?) -> Bool {
        let data = roomDataForProcessing
        let failure = error
        Task { @MainActor [onData] in onData?(data, failure) }
        return false
    }

    func captureView(didPresent processedResult: CapturedRoom, error: Error?) {}
}

/// Las chinchetas de los dispositivos etiquetados, mantenidas sobre el sitio de la habitación donde se pusieron mientras la
/// cámara se mueve. UIKit simple movido una vez por fotograma por un display link: sin cambios de estado de SwiftUI
/// por fotograma, y ningún fotograma AR se guarda pasado el tick que lo lee.
final class ScanOverlayView: UIView {
    var onTap: ((CGPoint) -> Void)?
    var onChoose: ((String) -> Void)?
    var onRemove: ((String) -> Void)?
    private weak var session: ARSession?
    private var pins: [String: PinView] = [:]
    private var positions: [String: simd_float3] = [:]
    private var link: CADisplayLink?

    init(session: ARSession) {
        self.session = session
        super.init(frame: .zero)
        backgroundColor = .clear
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped(_:))))
    }

    required init?(coder: NSCoder) { nil }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        onTap?(gesture.location(in: self))
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stop() } else if link == nil {
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            link.add(to: .main, forMode: .common)
            self.link = link
        }
    }

    func stop() {
        link?.invalidate()
        link = nil
    }

    func show(_ tags: [RoomScan.Tag]) {
        let ids = Set(tags.map(\.id))
        for (id, pin) in pins where !ids.contains(id) {
            UIView.animate(withDuration: 0.2, animations: { pin.alpha = 0 }) { _ in pin.removeFromSuperview() }
            pins[id] = nil
            positions[id] = nil
        }
        for tag in tags {
            positions[tag.id] = simd_float3(Float(tag.position.x), Float(tag.position.y), Float(tag.position.z))
            let pin = pins[tag.id] ?? {
                let pin = PinView()
                pin.isHidden = true
                addSubview(pin)
                pins[tag.id] = pin
                pin.pop()
                return pin
            }()
            pin.configure(tag, choose: { [weak self] in self?.onChoose?(tag.id) }, remove: { [weak self] in self?.onRemove?(tag.id) })
        }
        tick()
    }

    @objc private func tick() {
        guard !pins.isEmpty, let frame = session?.currentFrame else { return }
        let camera = frame.camera
        let view = camera.viewMatrix(for: .portrait)
        let size = bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (id, pin) in pins {
            guard let p = positions[id] else { continue }
            let local = view * simd_float4(p, 1)
            // Detrás de la cámara, o justo sobre ella.
            guard local.z < -0.15 else { pin.isHidden = true; continue }
            let screen = camera.projectPoint(p, orientation: .portrait, viewportSize: size)
            guard screen.x > -80, screen.x < size.width + 80, screen.y > -40, screen.y < size.height + 120 else {
                pin.isHidden = true
                continue
            }
            pin.isHidden = false
            pin.place(at: screen, distance: -local.z)
        }
        CATransaction.commit()
    }
}

/// Una cápsula con el símbolo y el nombre del dispositivo sobre un punto donde está; tocarla ofrece
/// elegir el dispositivo o quitar la chincheta.
private final class PinView: UIView {
    private let button = UIButton(configuration: .filled())
    private let dot = UIView()
    private let stem = UIView()

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: 160, height: 64))
        isUserInteractionEnabled = true
        stem.backgroundColor = UIColor.white.withAlphaComponent(0.7)
        dot.backgroundColor = .white
        dot.layer.cornerRadius = 6
        dot.layer.borderWidth = 2.5
        dot.layer.shadowColor = UIColor.black.cgColor
        dot.layer.shadowOpacity = 0.5
        dot.layer.shadowRadius = 4
        dot.layer.shadowOffset = .zero
        button.showsMenuAsPrimaryAction = true
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOpacity = 0.45
        button.layer.shadowRadius = 10
        button.layer.shadowOffset = CGSize(width: 0, height: 4)
        addSubview(stem)
        addSubview(dot)
        addSubview(button)
    }

    required init?(coder: NSCoder) { nil }

    func configure(_ tag: RoomScan.Tag, choose: @escaping () -> Void, remove: @escaping () -> Void) {
        let ac = tag.kind == "ac"
        let tint = ac ? UIColor(Theme.accent) : UIColor(Theme.warm)
        var config = UIButton.Configuration.filled()
        config.cornerStyle = .capsule
        config.baseBackgroundColor = UIColor(red: 0.06, green: 0.08, blue: 0.14, alpha: 0.86)
        config.baseForegroundColor = .white
        config.image = UIImage(systemName: ac ? "air.conditioner.horizontal.fill" : "lightbulb.fill",
                               withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        config.imagePadding = 6
        config.imageColorTransformer = UIConfigurationColorTransformer { _ in tint }
        config.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 11, bottom: 7, trailing: 12)
        var title = AttributedString(tag.name)
        title.font = .systemFont(ofSize: 13.5, weight: .semibold)
        config.attributedTitle = title
        if let device = tag.device {
            var subtitle = AttributedString(ConnectionLook.title(device.service))
            subtitle.font = .systemFont(ofSize: 11, weight: .medium)
            subtitle.foregroundColor = UIColor.white.withAlphaComponent(0.6)
            config.attributedSubtitle = subtitle
        }
        button.configuration = config
        button.titleLabel?.lineBreakMode = .byTruncatingTail
        button.menu = UIMenu(title: tag.name, children: [
            UIAction(title: tag.device == nil ? String(localized: "Choose the device…", comment: "Escaneo: menú de un dispositivo con chincheta")
                                              : String(localized: "Change the device…", comment: "Escaneo: menú de un dispositivo con chincheta"),
                     image: UIImage(systemName: "link")) { _ in choose() },
            UIAction(title: String(localized: "Remove", comment: "Escaneo: menú de un dispositivo con chincheta; quita la chincheta"), image: UIImage(systemName: "trash"), attributes: .destructive) { _ in remove() },
        ])
        button.accessibilityLabel = String(localized: "\(tag.name), pinned", comment: "VoiceOver: un dispositivo con chincheta durante un escaneo; el marcador es su nombre")
        dot.layer.borderColor = tint.cgColor
        let fitted = button.systemLayoutSizeFitting(CGSize(width: 220, height: 60))
        let width = min(220, max(60, fitted.width))
        bounds = CGRect(x: 0, y: 0, width: width, height: fitted.height + 30)
        button.frame = CGRect(x: 0, y: 0, width: width, height: fitted.height)
        stem.frame = CGRect(x: width / 2 - 1, y: fitted.height, width: 2, height: 18)
        dot.frame = CGRect(x: width / 2 - 6, y: fitted.height + 16, width: 12, height: 12)
    }

    /// Pone el punto en `point`, atenuando las chinchetas lejanas.
    func place(at point: CGPoint, distance: Float) {
        center = CGPoint(x: point.x, y: point.y - bounds.height / 2 + 8)
        alpha = distance > 7 ? 0.55 : 1
    }

    func pop() {
        transform = CGAffineTransform(scaleX: 0.3, y: 0.3)
        UIView.animate(withDuration: 0.45, delay: 0, usingSpringWithDamping: 0.6, initialSpringVelocity: 0.8) {
            self.transform = .identity
        }
    }
}
#endif
