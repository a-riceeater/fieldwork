import Foundation
import DrillCore
import DrillExport
import FieldworkEditor

// Coordinate sheets for the export sheet (the Mac's ExportSheet): the same PDF bytes on both
// platforms, rendered by the shared editor from the frontend's options.

/// PDF bytes of the coordinate sheets. `options` is JSON:
///   {"rounding":0.25,"includeNames":false,"includeSetCharts":true}
/// With a selection, only the selected performers are exported, in roster order.
@c(fw_editor_coordinate_pdf)
public func fw_editor_coordinate_pdf(_ handle: UInt64, _ options: UnsafePointer<UInt8>?, _ length: Int64, _ outChanges: UnsafeMutablePointer<UInt32>?,
                                     _ outData: UnsafeMutablePointer<UnsafeMutablePointer<UInt8>?>?, _ outLength: UnsafeMutablePointer<Int64>?) -> Int32 {
    outChanges?.pointee = 0
    guard let data = bytes(options, length) else { return failure(FWStatus.invalidArgument, "Missing options.", outData, outLength) }
    let json = (data.isEmpty ? [:] : (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]) ?? [:]
    guard let bridge = EditorRegistry.shared.editor(handle) else { return failure(FWStatus.invalidHandle, "Unknown editor handle.", outData, outLength) }
    bridge.lock.lock(); defer { bridge.lock.unlock() }
    let editor = bridge.editor
    let ids = editor.selection.isEmpty ? nil : editor.show.performers.map(\.id).filter { editor.selection.contains($0) }
    let rounding = (json["rounding"] as? Double).flatMap { [0.25, 0.5, 1].contains($0) ? $0 : nil } ?? 0.25
    let exportOptions = CoordinateExportOptions(performerIDs: ids, rounding: rounding, includeNames: json["includeNames"] as? Bool ?? false,
                                                includeSetCharts: json["includeSetCharts"] as? Bool ?? true)
    do {
        let pdf = try editor.coordinatePDF(options: exportOptions)
        outChanges?.pointee = bridge.drain()
        emit(pdf, outData, outLength)
        return FWStatus.ok
    } catch {
        outChanges?.pointee = bridge.drain()
        let message = (error as? DrillError)?.message ?? "\(error)"
        return failure(FWStatus.commandFailed, "The coordinate sheets could not be made: \(message)", outData, outLength)
    }
}
