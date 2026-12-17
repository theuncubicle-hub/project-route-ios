import SwiftUI

struct ArrivalWindow {
    var earliest = Date()
    var latest = Date().addingTimeInterval(3600)
}

struct StopOptions: View {
    let place: Place
    @Binding var window: ArrivalWindow?
    let makeLast: () -> Void

    var body: some View {
        DisclosureGroup {
            Toggle("Appointment or confirmed hours", isOn: Binding(
                get: { window != nil },
                set: { window = $0 ? ArrivalWindow() : nil }
            ))
            if let value = window {
                DatePicker("Arrive from", selection: Binding(
                    get: { value.earliest },
                    set: { window = ArrivalWindow(earliest: $0, latest: max(value.latest, $0)) }
                ))
                DatePicker("Arrive by", selection: Binding(
                    get: { value.latest },
                    set: { window = ArrivalWindow(earliest: value.earliest, latest: max(value.earliest, $0)) }
                ), in: value.earliest...)
                Text("Uses local time and includes waiting. Stop duration and future traffic are unknown.")
                    .font(.footnote)
            }
            Button("Refrigerated or frozen items? Move and lock last", action: makeLast)
                .buttonStyle(.borderless)
        } label: {
            VStack(alignment: .leading) {
                Text(place.name)
                Text(place.item.placemark.title ?? "").font(.caption).foregroundStyle(.secondary)
                if let window {
                    Text("Arrive by \(window.latest.formatted())").font(.caption)
                }
            }
        }
    }
}
