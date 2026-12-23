import AppLogic
import Core

/// The app's own drawings as SVG, to look at them on a PC without building the app.
enum Art {
    static func svg(_ name: String?, days: Set<Weekday>, joints: Set<Joint>, isDark: Bool) -> String? {
        switch name {
        case "week": week(days, isDark)
        case "body": body(joints, isDark)
        default: nil
        }
    }

    private static func hex(_ color: RGB) -> String {
        "rgb(\(Int(color.red * 255)),\(Int(color.green * 255)),\(Int(color.blue * 255)))"
    }

    private static let outline = hex(ColorToken.ground.dark)

    private static func path(_ points: [DrawingPoint], closed: Bool) -> String {
        "M" + points.map { "\(($0.x * 10).rounded() / 10) \(($0.y * 10).rounded() / 10)" }.joined(separator: "L") + (closed ? "Z" : "")
    }

    private static func stops(_ metal: Metal) -> String {
        metal.stops.map { "<stop offset=\"\($0.place)\" stop-color=\"\(hex($0.color))\"/>" }.joined()
    }

    private static func page(_ size: (width: Double, height: Double), _ isDark: Bool, _ defs: String, _ content: String) -> String {
        func color(_ token: ColorToken) -> String { hex(isDark ? token.dark : token.light) }
        return """
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(size.width) \(size.height)"><defs>\(defs)</defs>\
            <rect width="100%" height="100%" fill="\(color(.ground))"/>\(content)</svg>
            """
    }

    private static func week(_ days: Set<Weekday>, _ isDark: Bool) -> String {
        let hub = WeekWing.hub
        let defs = [("cold", Metal.cold), ("blazing", .blazing), ("finished", .finished)].map {
            "<radialGradient id=\"\($0.0)\" gradientUnits=\"userSpaceOnUse\" cx=\"\(hub.x)\" cy=\"\(hub.y)\" r=\"\(WeekWing.reach)\">\(stops($0.1))</radialGradient>"
        }.joined()
        let blades = WeekWing().blades.map { entry in
            // The first of the days is drawn as done, so all three metals can be seen.
            let isOn = days.contains(entry.day), metal = isOn ? (entry.day == days.min { $0.rawValue < $1.rawValue } ? "finished" : "blazing") : "cold"
            return """
                <path d="\(path(entry.blade.outline, closed: true))" fill="url(#\(metal))" stroke="\(outline)" stroke-width="2"/>\
                <path d="\(path(entry.blade.rib, closed: false))" fill="none" stroke="\(hex(Metal.groove))" stroke-opacity=".28" stroke-width="2"/>\
                <path d="\(path(entry.blade.edge, closed: false))" fill="none" stroke="\(hex(Metal.shine))" stroke-opacity="\(isOn ? 0.95 : 0.5)" stroke-width="2"/>\
                <text x="\(entry.label.x)" y="\(entry.label.y + 5)" text-anchor="middle" font-family="Poppins" font-weight="500" font-size="14" \
                fill="\(hex(isDark ? (isOn ? ColorToken.text : .textQuiet).dark : (isOn ? ColorToken.text : .textQuiet).light))">\(entry.day.short)</text>
                """
        }.joined()
        let bearing = "<circle cx=\"\(hub.x)\" cy=\"\(hub.y)\" r=\"\(WeekWing.hubRadius)\" fill=\"\(hex(ColorToken.surface.dark))\" stroke=\"\(hex(ColorToken.steel.dark))\" stroke-width=\"7\"/>"
            + "<text x=\"\(hub.x)\" y=\"\(hub.y + 10)\" text-anchor=\"middle\" font-family=\"Poppins\" font-weight=\"600\" font-size=\"28\" fill=\"\(hex(ColorToken.text.dark))\">\(days.count)</text>"
        return page(WeekWing.size, isDark, defs, blades + bearing)
    }

    private static func body(_ joints: Set<Joint>, _ isDark: Bool) -> String {
        let defs = "<linearGradient id=\"steel\" gradientUnits=\"userSpaceOnUse\" x1=\"60\" y1=\"0\" x2=\"260\" y2=\"640\">\(stops(.cold))</linearGradient>"
        let figure = BodyFigure()
        let plates = figure.plates.map {
            "<path d=\"\(path($0.outline, closed: true))\" fill=\"url(#steel)\" stroke=\"\(outline)\" stroke-width=\"2.5\"/>"
                + ($0.ridge.isEmpty ? "" : "<path d=\"\(path($0.ridge, closed: false))\" fill=\"none\" stroke=\"\(hex(Metal.shine))\" stroke-opacity=\".45\" stroke-width=\"2.5\" stroke-linecap=\"round\"/>")
        }.joined()
        let bearings = figure.joints.map { entry in
            let isOn = joints.contains(entry.joint)
            return "<circle cx=\"\(entry.place.x)\" cy=\"\(entry.place.y)\" r=\"\(entry.radius)\" fill=\"\(hex((isOn ? ColorToken.caution : .ground).dark))\" stroke=\"\(hex(ColorToken.steel.dark))\" stroke-width=\"4\"/>"
                + "<circle cx=\"\(entry.place.x)\" cy=\"\(entry.place.y)\" r=\"\(entry.radius * 0.4)\" fill=\"\(hex(isOn ? Metal.shine : ColorToken.edge.dark))\"/>"
        }.joined()
        return page(BodyFigure.size, isDark, defs, plates + bearings)
    }
}
