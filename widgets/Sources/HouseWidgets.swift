import SwiftUI
import WidgetKit

/// Cada widget y control que ofrece House Control, en el iPhone y el Mac.
@main
struct HouseWidgets: WidgetBundle {
    var body: some Widget {
        HomeWidget()
        ScenesWidget()
        LightWidget()
        RoomWidget()
        ClimateWidget()
        #if os(iOS)
        StatusWidget()
        #endif
        controls
    }

    @WidgetBundleBuilder
    private var controls: some Widget {
        if #available(iOS 18.0, macOS 26.0, *) {
            #if os(iOS)
            OpenAppControl()
            #endif
            AllLightsControl()
            LightControl()
            SceneControl()
            ClimateControl()
        }
    }
}
