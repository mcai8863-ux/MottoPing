import AppKit

let args = CommandLine.arguments
guard args.count == 3 else {
    fputs("Usage: make_app_icon.swift <input.png> <output.png>\n", stderr)
    exit(2)
}

let inputURL = URL(fileURLWithPath: args[1])
let outputURL = URL(fileURLWithPath: args[2])

guard let sourceImage = NSImage(contentsOf: inputURL),
      let sourceCG = sourceImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Could not read input image.\n", stderr)
    exit(1)
}

let outputSize = 1024
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
guard let context = CGContext(
    data: nil,
    width: outputSize,
    height: outputSize,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fputs("Could not create output context.\n", stderr)
    exit(1)
}

context.clear(CGRect(x: 0, y: 0, width: outputSize, height: outputSize))
context.interpolationQuality = .high

let clipRect = CGRect(x: 0, y: 0, width: outputSize, height: outputSize)
let cornerRadius = CGFloat(outputSize) * 0.205
let path = CGPath(
    roundedRect: clipRect.insetBy(dx: 1, dy: 1),
    cornerWidth: cornerRadius,
    cornerHeight: cornerRadius,
    transform: nil
)
context.addPath(path)
context.clip()

// Crop the chosen concept icon out of the screenshot, excluding the label below it.
let sourceRect = CGRect(x: 16, y: 33, width: 112, height: 112)
if let cropped = sourceCG.cropping(to: sourceRect) {
    context.draw(cropped, in: clipRect)
} else {
    fputs("Could not crop source image.\n", stderr)
    exit(1)
}

guard let outputCG = context.makeImage() else {
    fputs("Could not render output image.\n", stderr)
    exit(1)
}

let bitmap = NSBitmapImageRep(cgImage: outputCG)
bitmap.size = NSSize(width: outputSize, height: outputSize)
guard let png = bitmap.representation(using: .png, properties: [:]) else {
    fputs("Could not encode PNG.\n", stderr)
    exit(1)
}

try png.write(to: outputURL, options: .atomic)
