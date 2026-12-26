import Foundation
import Vision
import ImageIO

struct Line: Codable {
    let text: String
    let confidence: Float
    let x: Double
    let y: Double
    let width: Double
    let height: Double
}

func rotate(_ base: CGImagePropertyOrientation, _ turn: String) -> CGImagePropertyOrientation {
    switch (base, turn) {
    case (.up, "right"), (.left, "down"), (.down, "left"), (.right, "up"): return .right
    case (.up, "down"), (.right, "right"), (.down, "up"), (.left, "left"): return .down
    case (.up, "left"), (.right, "down"), (.down, "right"), (.left, "up"): return .left
    default: return base
    }
}

guard (2...3).contains(CommandLine.arguments.count),
      let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL, nil),
      let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
    FileHandle.standardError.write(Data("Immagine non leggibile\n".utf8))
    exit(1)
}

let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any]
let exif = (properties?[kCGImagePropertyOrientation as String] as? UInt32)
    .flatMap { CGImagePropertyOrientation(rawValue: $0) } ?? .up
let orientation = CommandLine.arguments.count == 3 ? rotate(exif, CommandLine.arguments[2]) : exif

let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.recognitionLanguages = ["it-IT", "en-US", "fr-FR", "de-DE", "es-ES"]
request.usesLanguageCorrection = false

do {
    try VNImageRequestHandler(cgImage: image, orientation: orientation, options: [:]).perform([request])
    let lines = (request.results ?? []).compactMap { observation -> Line? in
        guard let candidate = observation.topCandidates(1).first else { return nil }
        let box = observation.boundingBox
        return Line(text: candidate.string, confidence: candidate.confidence,
                    x: box.minX, y: 1 - box.midY, width: box.width, height: box.height)
    }
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys]
    FileHandle.standardOutput.write(try encoder.encode(lines))
} catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(1)
}
