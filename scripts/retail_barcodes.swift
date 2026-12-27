// Local macOS scan. Multiple and missing codes stay explicit for review.
// swift scripts/retail_barcodes.swift snapshot/photos/* > snapshot/barcodes.jsonl
import Foundation
import Vision

struct Scan: Encodable {
    let file: String
    let candidates: [String]
    let error: String?
}

let encoder = JSONEncoder()
encoder.outputFormatting = [.sortedKeys]
for path in CommandLine.arguments.dropFirst() {
    let file = URL(fileURLWithPath: path)
    let request = VNDetectBarcodesRequest()
    request.symbologies = [.ean13, .ean8]
    let row: Scan
    do {
        try VNImageRequestHandler(url: file, options: [:]).perform([request])
        let values = (request.results ?? []).compactMap { $0.payloadStringValue }
        row = Scan(file: file.lastPathComponent, candidates: Set(values).sorted(), error: nil)
    } catch {
        row = Scan(file: file.lastPathComponent, candidates: [], error: error.localizedDescription)
    }
    FileHandle.standardOutput.write(try encoder.encode(row))
    FileHandle.standardOutput.write(Data([10]))
}
