import Foundation

// The exporter wants the atlas under the names the other games use.
extension Atlas {
    var width: Int { size }
    var height: Int { size }
}
extension AtlasRect { var pixelSize: CGSize { pixel.size } }
extension FontStyle { var rawValue: Int { Self.allCases.firstIndex(of: self)! } }
