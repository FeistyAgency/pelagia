import Foundation

/// Everything the user can change, kept in UserDefaults.
final class Settings {
    static let shared=Settings(); let d=UserDefaults.standard
    init() { d.register(defaults:["view":"beach","mood":Mood.live.rawValue,"spot":Spot.home.name,"quality":"auto","monitor":true,"drift":false,"driftMinutes":20.0,"live":false,"timeMode":"now","batteryRest":false,"picture":"","showPicture":true,"pictureSize":0.78]) }
    var view: String { get{d.string(forKey:"view")!} set{d.set(newValue,forKey:"view")} }
    var mood: Mood { get{Mood(rawValue:d.string(forKey:"mood")!) ?? .live} set{d.set(newValue.rawValue,forKey:"mood")} }
    var spot: Spot { get{let n=d.string(forKey:"spot")!; return Spot.all.first{$0.name==n} ?? Spot.home} set{d.set(newValue.name,forKey:"spot")} }
    var quality: String { get{d.string(forKey:"quality")!} set{d.set(newValue,forKey:"quality")} }
    var monitor: Bool { get{d.bool(forKey:"monitor")} set{d.set(newValue,forKey:"monitor")} }
    var drift: Bool { get{d.bool(forKey:"drift")} set{d.set(newValue,forKey:"drift")} }
    var live: Bool { get{d.bool(forKey:"live")} set{d.set(newValue,forKey:"live")} }
    var timeMode: String { get{d.string(forKey:"timeMode")!} set{d.set(newValue,forKey:"timeMode")} }
    var picture: String { get{d.string(forKey:"picture")!} set{d.set(newValue,forKey:"picture")} }
    var showPicture: Bool { get{d.bool(forKey:"showPicture")} set{d.set(newValue,forKey:"showPicture")} }
    var pictureSize: Double { get{d.double(forKey:"pictureSize")} set{d.set(newValue,forKey:"pictureSize")} }
    var batteryRest: Bool { get{d.bool(forKey:"batteryRest")} set{d.set(newValue,forKey:"batteryRest")} }
}
