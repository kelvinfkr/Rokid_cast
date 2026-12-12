import CoreML
import Foundation

guard CommandLine.arguments.count >= 3 else {
    print("usage: compile_model.swift <input.mlpackage> <output.mlmodelc>")
    exit(2)
}
let package = URL(fileURLWithPath: CommandLine.arguments[1])
let output = URL(fileURLWithPath: CommandLine.arguments[2])
let compiled = try MLModel.compileModel(at: package)
try? FileManager.default.removeItem(at: output)
try FileManager.default.copyItem(at: compiled, to: output)
print("compiled:", output.path)
