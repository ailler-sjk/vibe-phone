import Foundation
import CoreImage
import AppKit

// Usage: vibe-qr <text> <output.png>
// Uses the system CIQRCodeGenerator so no third-party dependency is needed.
let args = CommandLine.arguments
guard args.count >= 3 else { exit(2) }
let text = args[1]
let output = args[2]
guard let data = text.data(using: .utf8),
      let filter = CIFilter(name: "CIQRCodeGenerator") else { exit(3) }
filter.setValue(data, forKey: "inputMessage")
filter.setValue("M", forKey: "inputCorrectionLevel")
guard let qr = filter.outputImage else { exit(4) }

let scale: CGFloat = 8
let pad: CGFloat = 4 * scale
let scaled = qr.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
let extent = scaled.extent
let canvas = CGRect(x: 0, y: 0, width: extent.width + 2 * pad, height: extent.height + 2 * pad)
let background = CIImage(color: CIColor.white).cropped(to: canvas)
let shifted = scaled.transformed(by: CGAffineTransform(translationX: pad, y: pad))
let image = shifted.composited(over: background)

let rep = NSCIImageRep(ciImage: image)
let nsImage = NSImage(size: rep.size)
nsImage.addRepresentation(rep)
guard let tiff = nsImage.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else { exit(5) }
do {
    try png.write(to: URL(fileURLWithPath: output))
} catch {
    exit(6)
}
