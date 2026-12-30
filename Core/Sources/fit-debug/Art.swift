import AppLogic
import Core
import Foundation

/// The app's own drawings as SVG, to look at them on a PC without building the app.
enum Art {
    /// Set once, from the options.
    nonisolated(unsafe) static var theme = ProcessInfo.processInfo.environment["THEME"].flatMap(Theme.init(rawValue:)) ?? .midnight
    nonisolated(unsafe) static var look = Look.dark

    static func svg(_ name: String?, days: Set<Weekday>, joints: Set<Joint>) -> String? {
        switch name {
        case "week": week(days)
        case "body": body(joints)
        default: nil
        }
    }

    private static func hex(_ color: RGB) -> String {
        "rgb(\(Int(color.red * 255)),\(Int(color.green * 255)),\(Int(color.blue * 255)))"
    }

    private static var outline: String { hex(ColorToken.ground.color(.dark, in: theme)) }

    private static func path(_ points: [DrawingPoint], closed: Bool) -> String {
        "M" + points.map { "\(($0.x * 10).rounded() / 10) \(($0.y * 10).rounded() / 10)" }.joined(separator: "L") + (closed ? "Z" : "")
    }

    private static func stops(_ metal: Metal) -> String {
        metal.stops(look, in: theme).map { "<stop offset=\"\($0.place)\" stop-color=\"\(hex($0.color))\"/>" }.joined()
    }

    private static func page(_ size: (width: Double, height: Double), _ defs: String, _ content: String) -> String {
        func color(_ token: ColorToken) -> String { hex(token.color(look, in: theme)) }
        return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(size.width) \(size.height)"><defs>\(defs)</defs>\
            <rect width="100%" height="100%" fill="\(color(.ground))"/>\(content)</svg>
            """
    }

    private static func week(_ days: Set<Weekday>) -> String {
        let hub = WeekWing.hub
        let defs = [("cold", Metal.cold), ("blazing", .blazing), ("burning", .burning), ("finished", .finished)].map {
            "<radialGradient id=\"\($0.0)\" gradientUnits=\"userSpaceOnUse\" cx=\"\(hub.x)\" cy=\"\(hub.y)\" r=\"\(WeekWing.reach)\">\(stops($0.1))</radialGradient>"
        }.joined()
        let blades = WeekWing().blades.map { entry in
            // The first of the days is drawn as done, the second as today and the rest as chosen, so every metal can be seen.
            let place = days.sorted { $0.rawValue < $1.rawValue }.firstIndex(of: entry.day), isOn = place != nil
            let metal = place.map { ["finished", "burning"].dropFirst($0).first ?? "blazing" } ?? "cold"
            return """
                <path d="\(path(entry.blade.outline, closed: true))" fill="url(#\(metal))" stroke="\(outline)" stroke-width="2"/>\
                <path d="\(path(entry.blade.rib, closed: false))" fill="none" stroke="\(hex(Metal.groove))" stroke-opacity=".28" stroke-width="2"/>\
                <path d="\(path(entry.blade.edge, closed: false))" fill="none" stroke="\(hex(Metal.shine))" stroke-opacity="\(isOn ? 0.95 : 0.5)" stroke-width="2"/>\
                <text x="\(entry.label.x)" y="\(entry.label.y + 5)" text-anchor="middle" font-family="Bricolage Grotesque Medium" font-weight="500" font-size="14" \
                fill="\(hex((isOn ? ColorToken.text : .textQuiet).color(look, in: theme)))">\(entry.day.short)</text>
                """
        }.joined()
        let bearing = "<circle cx=\"\(hub.x)\" cy=\"\(hub.y)\" r=\"\(WeekWing.hubRadius)\" fill=\"\(hex(ColorToken.surface.color(.dark, in: theme)))\" stroke=\"\(hex(ColorToken.steel.color(.dark, in: theme)))\" stroke-width=\"7\"/>"
            + "<text x=\"\(hub.x)\" y=\"\(hub.y + 10)\" text-anchor=\"middle\" font-family=\"Big Shoulders Display ExtraBold\" font-size=\"36\" fill=\"\(hex(ColorToken.text.color(.dark, in: theme)))\">\(days.count)</text>"
        return page(WeekWing.size, defs, blades + bearing)
    }

    private static func body(_ joints: Set<Joint>) -> String {
        let defs = "<linearGradient id=\"steel\" gradientUnits=\"userSpaceOnUse\" x1=\"60\" y1=\"0\" x2=\"260\" y2=\"640\">\(stops(.cold))</linearGradient>"
        let figure = BodyFigure()
        let plates = figure.plates.map {
            "<path d=\"\(path($0.outline, closed: true))\" fill=\"url(#steel)\" stroke=\"\(outline)\" stroke-width=\"2.5\"/>"
                + ($0.ridge.isEmpty ? "" : "<path d=\"\(path($0.ridge, closed: false))\" fill=\"none\" stroke=\"\(hex(Metal.shine))\" stroke-opacity=\".45\" stroke-width=\"2.5\" stroke-linecap=\"round\"/>")
        }.joined()
        let bearings = figure.joints.map { entry in
            let isOn = joints.contains(entry.joint)
            return "<circle cx=\"\(entry.place.x)\" cy=\"\(entry.place.y)\" r=\"\(entry.radius)\" fill=\"\(hex((isOn ? ColorToken.caution : .ground).color(.dark, in: theme)))\" stroke=\"\(hex(ColorToken.steel.color(.dark, in: theme)))\" stroke-width=\"4\"/>"
                + "<circle cx=\"\(entry.place.x)\" cy=\"\(entry.place.y)\" r=\"\(entry.radius * 0.4)\" fill=\"\(hex(isOn ? Metal.shine : ColorToken.edge.color(.dark, in: theme)))\"/>"
        }.joined()
        return page(BodyFigure.size, defs, plates + bearings)
    }
}
