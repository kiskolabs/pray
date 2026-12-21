import Foundation
import NaturalLanguage

guard let encoder = NLEmbedding.sentenceEmbedding(for: .english) else {
    fatalError("English sentence model unavailable")
}

let texts = try JSONDecoder().decode([String].self, from: FileHandle.standardInput.readDataToEndOfFile())
let start = ProcessInfo.processInfo.systemUptime
var vectors = [Float]()
vectors.reserveCapacity(texts.count * encoder.dimension)
for text in texts {
    guard let vector = encoder.vector(for: text), vector.count == encoder.dimension else {
        fatalError("Missing sentence embedding")
    }
    vectors.append(contentsOf: vector.map(Float.init))
}
let elapsed = ProcessInfo.processInfo.systemUptime - start
let info = ["revision": Double(encoder.revision), "dimension": Double(encoder.dimension),
            "seconds": elapsed, "items": Double(texts.count)]
FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject: info))
FileHandle.standardOutput.write(Data([10]))
vectors.withUnsafeBytes { FileHandle.standardOutput.write(Data($0)) }
