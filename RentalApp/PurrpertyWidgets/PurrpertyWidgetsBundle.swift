//
//  PurrpertyWidgetsBundle.swift
//  PurrpertyWidgets
//
//  Everything the extension provides: the Rent and Repairs widgets, and
//  the repair-visit and showing Live Activities.
//

import WidgetKit
import SwiftUI

@main
struct PurrpertyWidgetsBundle: WidgetBundle {
    var body: some Widget {
        RentWidget()
        RepairsWidget()
        ToDoWidget()
        RepairVisitLiveActivity()
        ShowingLiveActivity()
    }
}
