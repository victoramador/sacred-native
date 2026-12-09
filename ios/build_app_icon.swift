import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let input = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2])
let size = 1024

guard let source = CGImageSourceCreateWithURL(input as CFURL, nil),
      let emblem = CGImageSourceCreateImageAtIndex(source, 0, nil),
      let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                              bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
    fatalError("Could not read the Sacred Native emblem")
}

let canvas = CGRect(x: 0, y: 0, width: size, height: size)
context.setFillColor(red: 16.0 / 255, green: 20.0 / 255, blue: 22.0 / 255, alpha: 1)
context.fill(canvas)
context.interpolationQuality = .high
context.draw(emblem, in: canvas)

guard let icon = context.makeImage(),
      let destination = CGImageDestinationCreateWithURL(output as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fatalError("Could not prepare the iOS app icon")
}
CGImageDestinationAddImage(destination, icon, nil)
guard CGImageDestinationFinalize(destination) else { fatalError("Could not write the iOS app icon") }
