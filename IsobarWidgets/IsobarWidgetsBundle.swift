import WidgetKit
import SwiftUI

@main
struct IsobarWidgetsBundle: WidgetBundle {
    var body: some Widget {
        SmallPressureWidget()
        MediumPressureWidget()
        LockCircularWidget()
        LockRectangularWidget()
        LogHeadacheControl()
    }
}
