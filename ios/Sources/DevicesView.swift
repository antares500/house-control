import SwiftUI
import HouseCore

/// Un dispositivo de una plataforma conectada, como lo lista `DeviceHub.allDevices`.
struct RealDevice: Identifiable, Hashable {
    let raw: [String: Any]
    var service: String { raw["service"] as? String ?? "" }
    var deviceId: String { raw["id"] as? String ?? "" }
    var id: String { "\(service)|\(deviceId)" }
    var ref: PlanEditor.DeviceRef { .init(service: service, id: deviceId) }
    var name: String { raw["name"] as? String ?? deviceId }
    var kind: String { raw["kind"] as? String ?? "light" }
    var capabilities: [String] { raw["capabilities"] as? [String] ?? [] }
    var online: Bool { raw["online"] as? Bool ?? true }
    var room: String? { (raw["room"] as? String).flatMap { $0.isEmpty ? nil : $0 } }
    var detail: String { [room, raw["detail"] as? String].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ") }

    static func == (a: RealDevice, b: RealDevice) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

/// Carga los dispositivos de cada plataforma conectada una vez por pantalla.
@MainActor
@Observable
final class DeviceCatalog {
    private(set) var devices: [RealDevice] = []
    private(set) var errors: [String: String] = [:]
    private(set) var loading = false
    private(set) var loaded = false

    func load(_ model: AppModel) async {
        loading = true
        let (list, problems) = await model.allDevices()
        devices = list.map(RealDevice.init(raw:)).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        errors = problems
        loading = false
        loaded = true
    }

    func device(_ ref: PlanEditor.DeviceRef?) -> RealDevice? {
        guard let ref else { return nil }
        return devices.first { $0.ref == ref }
    }
}

/// Cada lámpara y aire acondicionado del plano y el dispositivo real al que está enlazado; tocar uno elige
/// su dispositivo de la lista de todo lo que tienen las plataformas conectadas.
struct DevicesView: View {
    @Environment(AppModel.self) private var model
    @State private var catalog = DeviceCatalog()
    @State private var picking: PlanEditor.Item?
    @State private var pickingSensor: PlanEditor.Item?
    @State private var adding = false

    private var editor: PlanEditor? { model.currentPlan.map(PlanEditor.init(plan:)) }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                if !model.hasAnyConnection {
                    noConnections
                } else if let errors = errorText {
                    ProblemLabel(text: errors)
                }
                if let editor {
                    ForEach(editor.rooms) { room in
                        let items = editor.items.filter { $0.room == room.id }
                        if !items.isEmpty { roomSection(room, items) }
                    }
                    if editor.items.isEmpty {
                        Card(padding: 16) {
                            Text("This home has no lamps or air conditioners yet. Add your devices to a room, or draw them in the editor.")
                                .font(.system(size: 15)).foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if model.hasAnyConnection {
                    Button { adding = true } label: { Label("Add devices to a room", systemImage: "plus") }
                        .buttonStyle(PrimaryButtonStyle())
                        .disabled(!catalog.loaded)
                }
                Footnote(text: model.activePlan != "custom"
                         ? (Device.isPad ? String(localized: "Linking a device turns this demo into your own home, saved on this iPad.")
                                         : String(localized: "Linking a device turns this demo into your own home, saved on this iPhone."))
                         : model.macName.map { String(localized: "Changes are saved at once and reach \($0).", comment: "Dispositivos: el marcador es el nombre del ordenador enlazado") }
                            ?? String(localized: "Changes are saved at once."))
            }
            .padding(.horizontal, 18)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .readableWidth()
        }
        .background(Theme.background)
        .navigationTitle("Devices")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.background, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                if catalog.loading { ProgressView().tint(Theme.muted) }
            }
        }
        .refreshable { await catalog.load(model) }
        .task { if !catalog.loaded { await catalog.load(model) } }
        .sheet(item: $picking) { item in
            DevicePicker(title: item.name, kind: item.kind == .ac ? "ac" : "light", current: item.link,
                         used: editor?.usedDevices ?? [:], catalog: catalog) { device in
                model.editPlan { $0.link(item.id, to: device?.raw) }
                Haptics.shared.play("success")
            }
            .environment(model)
        }
        .sheet(item: $pickingSensor) { item in
            DevicePicker(title: String(localized: "\(item.name) · room temperature", comment: "Título del selector de termómetro de un aire acondicionado; el marcador es el nombre del aire acondicionado"), kind: "sensor", current: item.sensor,
                         used: editor?.usedDevices ?? [:], catalog: catalog,
                         // Un sensor de contacto ni un interruptor miden la habitación: fuera del termómetro.
                         include: { !$0.capabilities.contains("contact")
                             && !$0.capabilities.contains("button")
                             && ($0.service != "smartlife" || item.link?.service == "smartlife") }) { device in
                model.editPlan { $0.setSensor(item.id, to: device?.raw) }
                Haptics.shared.play("success")
            }
            .environment(model)
        }
        .sheet(isPresented: $adding) {
            AddDevicesView(catalog: catalog, used: editor?.usedDevices ?? [:], rooms: editor?.rooms ?? [])
                .environment(model)
        }
    }

    private var errorText: String? {
        let list = catalog.errors.map { "\(ConnectionLook.title($0.key)): \($0.value)" }
        return list.isEmpty ? nil : list.sorted().joined(separator: "\n")
    }

    private var noConnections: some View {
        Card(padding: 16) {
            HStack(alignment: .top, spacing: 14) {
                IconBadge(symbol: "link", tint: Theme.warm)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Nothing connected yet").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text)
                    Text(AppModel.includesSmartLife
                         ? String(localized: "Connect Smart Life, Home Assistant, Philips Hue, Homebridge or Apple Home in Settings first; their devices then appear here to choose from.")
                         : String(localized: "Connect Home Assistant, Philips Hue, Homebridge or Apple Home in Settings first; their devices then appear here to choose from."))
                        .font(.system(size: 14)).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func roomSection(_ room: PlanEditor.Room, _ items: [PlanEditor.Item]) -> some View {
        VStack(spacing: 10) {
            SectionTitle(verbatim: room.title)
            Card {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    if index > 0 { RowDivider() }
                    Button { if model.hasAnyConnection { picking = item } } label: { row(item) }
                        .buttonStyle(RowButtonStyle())
                        .disabled(!model.hasAnyConnection)
                    if item.kind == .ac, model.hasAnyConnection {
                        Button { pickingSensor = item } label: { sensorRow(item) }
                            .buttonStyle(RowButtonStyle())
                    }
                }
            }
        }
    }

    private func row(_ item: PlanEditor.Item) -> some View {
        let device = catalog.device(item.link)
        return HStack(spacing: 14) {
            IconBadge(symbol: item.kind == .ac ? "air.conditioner.horizontal.fill" : item.outlet ? "powerplug.fill" : "lightbulb.fill",
                      tint: item.link == nil ? Theme.muted : (item.kind == .ac ? Theme.accent : Theme.warm))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                HStack(spacing: 6) {
                    if let link = item.link {
                        Image(systemName: ConnectionLook.symbol(link.service))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(ConnectionLook.tint(link.service))
                        Text(device?.name ?? (catalog.loaded ? String(localized: "Not found right now", comment: "Dispositivos: el dispositivo enlazado falta de la lista de su plataforma") : ConnectionLook.title(link.service)))
                            .foregroundStyle(device == nil && catalog.loaded ? Theme.red : Theme.muted)
                        if let device, !device.online { Text("· offline", comment: "Dispositivos: tras el nombre de un dispositivo enlazado").foregroundStyle(Theme.red) }
                    } else {
                        Text("Simulated", comment: "Dispositivos: una lámpara o aire acondicionado no enlazado a un dispositivo real").foregroundStyle(Theme.faint)
                    }
                }
                .font(.system(size: 13.5))
                .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(minHeight: 62)
        .accessibilityElement(children: .combine)
        .accessibilityHint("Choose the real device")
    }

    private func sensorRow(_ item: PlanEditor.Item) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "thermometer.medium").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
            Text("Room temperature").font(.system(size: 14)).foregroundStyle(Theme.muted)
            Spacer(minLength: 8)
            Text(catalog.device(item.sensor)?.name ?? (item.sensor == nil ? String(localized: "Estimated", comment: "Dispositivos: la temperatura de la habitación no tiene termómetro y es estimada")
                                                      : String(localized: "Not found right now", comment: "Dispositivos: el dispositivo enlazado falta de la lista de su plataforma")))
                .font(.system(size: 14)).foregroundStyle(Theme.faint).lineLimit(1)
        }
        .padding(.leading, 64)
        .padding(.trailing, 14)
        .frame(minHeight: 40)
        .padding(.bottom, 6)
    }
}

/// La lista de dispositivos reales de un tipo al que enlazar una lámpara, un aire acondicionado o un termómetro.
struct DevicePicker: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let kind: String
    let current: PlanEditor.DeviceRef?
    let used: [PlanEditor.DeviceRef: String]
    let catalog: DeviceCatalog
    var include: (RealDevice) -> Bool = { _ in true }
    let choose: (RealDevice?) -> Void
    @State private var search = ""

    private var candidates: [RealDevice] {
        catalog.devices.filter { $0.kind == kind && include($0) }
            .filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) || ($0.room ?? "").localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    Card {
                        option(nil, name: kind == "sensor" ? String(localized: "None — estimated", comment: "Selector de termómetro: sin termómetro, la temperatura es estimada")
                                               : String(localized: "Not linked — simulated", comment: "Selector de dispositivos: ningún dispositivo real"), detail: nil, symbol: "circle.dashed")
                    }
                    ForEach(["smartlife", "homeassistant", "hue", "homebridge", "homekit",
                                     "aqara", "tapo", "xiaomi", "ring", "smartThings", "4heat", "aristonNet"], id: \.self) { service in
                        let list = candidates.filter { $0.service == service }
                        if !list.isEmpty {
                            VStack(spacing: 10) {
                                SectionTitle(verbatim: ConnectionLook.title(service))
                                Card {
                                    ForEach(Array(list.enumerated()), id: \.element.id) { index, device in
                                        if index > 0 { RowDivider() }
                                        option(device, name: device.name, detail: detailLine(device), symbol: ConnectionLook.symbol(service))
                                    }
                                }
                            }
                        }
                    }
                    if catalog.loaded, candidates.isEmpty {
                        Card(padding: 16) {
                            Text(search.isEmpty ? String(localized: "None of your connected platforms has a device of this kind.")
                                 : String(localized: "Nothing matches “\(search)”.", comment: "La búsqueda no encontró nada; el marcador es lo que se escribió"))
                                .font(.system(size: 14.5))
                                .foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .readableWidth()
            }
            .background(Theme.background)
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search devices")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .overlay { if catalog.loading && !catalog.loaded { ProgressView().tint(Theme.muted) } }
        }
        .presentationBackground(Theme.background)
        .presentationDragIndicator(.visible)
        .preferredColorScheme(Theme.esquema)
    }

    private func detailLine(_ device: RealDevice) -> String? {
        var parts = [device.detail]
        if !device.online { parts.append(String(localized: "offline", comment: "Selector de dispositivos: un dispositivo que no responde, en una lista tras su habitación")) }
        if let user = used[device.ref], device.ref != current {
            parts.append(String(localized: "used by \(user)", comment: "Selector de dispositivos: el dispositivo ya está enlazado; el marcador es la lámpara o el aire acondicionado del plano"))
        }
        let line = parts.filter { !$0.isEmpty }.joined(separator: " · ")
        return line.isEmpty ? nil : line
    }

    private func option(_ device: RealDevice?, name: String, detail: String?, symbol: String) -> some View {
        let selected = device?.ref == current
        return Button {
            choose(device)
            dismiss()
        } label: {
            HStack(spacing: 12) {
                IconBadge(symbol: symbol,
                          tint: device.map { ConnectionLook.tint($0.service) } ?? Theme.muted,
                          size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(device?.online == false ? Theme.muted : Theme.text)
                        .lineLimit(1)
                    if let detail {
                        Text(detail).font(.system(size: 13))
                            .foregroundStyle(Theme.muted).lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 0)
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 21)).foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Elige dispositivos reales que aún no están en el plano y los pone en una habitación, enlazados.
struct AddDevicesView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let catalog: DeviceCatalog
    let used: [PlanEditor.DeviceRef: String]
    let rooms: [PlanEditor.Room]
    @State private var chosen: Set<String> = []
    @State private var room = ""
    @State private var newRoom = ""
    @State private var showAll = false

    private static let newRoomTag = "\u{0}new"

    private var candidates: [RealDevice] {
        catalog.devices.filter { $0.kind != "sensor" && (showAll || used[$0.ref] == nil) }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    VStack(spacing: 10) {
                        SectionTitle("Room")
                        // Habitaciones como chips, no como Picker de
                        // lista con su «>» de sistema.
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(rooms) { habitacion in
                                    chip(habitacion.title, id: habitacion.id)
                                }
                                chip(String(localized: "New room…"),
                                     id: Self.newRoomTag)
                            }
                            .padding(.horizontal, 2)
                        }
                        if room == Self.newRoomTag {
                            Card(padding: 14) {
                                TextField("Room name", text: $newRoom)
                                    .autocorrectionDisabled()
                                    .font(.system(size: 16))
                                    .foregroundStyle(Theme.text)
                                    .textInputAutocapitalization(.words)
                            }
                        }
                        Footnote(text: String(localized: "They are spread over the room; drag them into place later in the editor."))
                    }
                    ForEach(["light", "ac"], id: \.self) { kind in
                        let list = candidates.filter { $0.kind == kind }
                        if !list.isEmpty {
                            VStack(spacing: 10) {
                                SectionTitle(verbatim: kind == "ac"
                                    ? String(localized: "Air conditioners")
                                    : String(localized: "Lights and plugs"))
                                Card {
                                    ForEach(Array(list.enumerated()),
                                            id: \.element.id) { index, device in
                                        if index > 0 { RowDivider() }
                                        row(device)
                                    }
                                }
                            }
                        }
                    }
                    Card {
                        Toggle(isOn: $showAll) {
                            Text("Show devices already in the plan")
                                .font(.system(size: 15.5, weight: .semibold))
                                .foregroundStyle(Theme.text)
                        }
                        .tint(Theme.accent)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 54)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .readableWidth()
            }
            .background(Theme.background)
            .navigationTitle("Add devices")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(chosen.isEmpty ? String(localized: "Add", comment: "Añadir dispositivos: botón sin nada elegido aún")
                           : String(localized: "Add \(chosen.count)", comment: "Añadir dispositivos: botón; el número de dispositivos elegidos")) { add() }
                        .fontWeight(.semibold)
                        .disabled(chosen.isEmpty || (room == Self.newRoomTag && newRoom.trimmingCharacters(in: .whitespaces).isEmpty))
                }
            }
            .onAppear { if room.isEmpty { room = rooms.first?.id ?? Self.newRoomTag } }
        }
        .presentationBackground(Theme.background)
        .presentationDragIndicator(.visible)
        .preferredColorScheme(Theme.esquema)
    }

    private func chip(_ titulo: String, id: String) -> some View {
        let elegido = room == id
        return Button {
            withAnimation(.snappy) { room = id }
            Haptics.shared.play("tick")
        } label: {
            Text(verbatim: titulo)
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(elegido ? Theme.onAccent : Theme.text)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 14)
                .frame(minHeight: 38)
                .background(elegido ? Theme.accentStrong : Theme.surfaceHigh,
                            in: Capsule())
                .overlay(Capsule().strokeBorder(
                    elegido ? Color.clear : Theme.line))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(elegido ? .isSelected : [])
    }

    private func row(_ device: RealDevice) -> some View {
        let on = chosen.contains(device.id)
        return Button {
            if on { chosen.remove(device.id) } else { chosen.insert(device.id) }
            Haptics.shared.play("tick")
        } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(on ? Theme.accent : Theme.faint)
                    .contentTransition(.symbolEffect(.replace))
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.name)
                        .font(.system(size: 15.5, weight: .semibold))
                        .foregroundStyle(Theme.text).lineLimit(1)
                    Text([ConnectionLook.title(device.service), device.detail,
                          device.online ? nil : String(localized: "offline", comment: "Selector de dispositivos: un dispositivo que no responde, en una lista tras su habitación"),
                          used[device.ref].map { String(localized: "in the plan as \($0)", comment: "Añadir dispositivos: el dispositivo ya está en el plano; el marcador es su nombre ahí") }]
                        .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 13)).foregroundStyle(Theme.muted)
                        .lineLimit(2).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 58)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowButtonStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func add() {
        let devices = catalog.devices.filter { chosen.contains($0.id) }.map(\.raw)
        let name = newRoom.trimmingCharacters(in: .whitespaces)
        let target = room
        model.editPlan { editor in
            let id = target == Self.newRoomTag ? editor.addRoom(named: name) : target
            editor.add(devices, to: id)
        }
        Haptics.shared.play("success")
        dismiss()
    }
}
