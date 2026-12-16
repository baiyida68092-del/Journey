// From the project root, run
// unzip -p cities15000.zip cities15000.txt | xcrun swift Tools/BuildJourneyPlaces.swift > MyApp/JourneyPlaces.tsv
// Source and attribution are in MyApp/GeoNames-LICENSE.txt.
import Foundation

func folded(_ text: String) -> String {
    text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        .filter(\.isLetter)
}

let simplified = StringTransform("Traditional-Simplified")
let generic = Set(["市区", "城区", "中心", "城关", "城东", "城西", "城北", "城南", "新城", "新区", "东城", "西城", "街道", "人民政府", "市政府", "特别市"])
func localized(_ fields: [String]) -> String? {
    let country = fields[8]
    let ascii = folded(fields[2])
    var options: [String] = []
    for raw in fields[3].split(separator: ",") where (2...12).contains(raw.count) {
        guard raw.unicodeScalars.allSatisfy({ (0x3400...0x9fff).contains($0.value) }),
              var name = String(raw).applyingTransform(simplified, reverse: false) else { continue }
        if name.count > 2 && name.hasSuffix("市") { name.removeLast() }
        guard !generic.contains(name), !options.contains(name) else { continue }
        if country == "CN" {
            let romanized = folded(name.applyingTransform(.mandarinToLatin, reverse: false) ?? "")
            if romanized == ascii { return name }
        }
        options.append(name)
    }
    if country == "CN", options.count > 1 {
        if let main = options.first(where: { fields[3].contains($0 + "市") }) { return main }
        if let main = options.first(where: { $0.hasSuffix("区") || $0.hasSuffix("县") }) { return main }
    }
    if let name = options.min(by: { $0.count < $1.count }) { return name }
    guard country != "CN", fields[1].count <= 18, fields[1].count > 1 else { return nil }
    return fields[1]
}

while let row = readLine() {
    let f = row.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
    guard f.count == 19, let lat = Double(f[4]), let lon = Double(f[5]), let population = Int(f[14]),
          ["PPLC", "PPLA", "PPLA2", "PPLA3", "PPLA4", "PPL", "PPLX", "PPLS"].contains(f[7]),
          let name = localized(f) else { continue }
    let city = ["PPLC", "PPLA", "PPLA2"].contains(f[7]) || (population > 600_000 && f[8] != "CN" && f[7] == "PPL")
    let radius = city ? (population >= 1_000_000 ? 19 : population >= 200_000 ? 11 : 6)
                      : (population >= 100_000 ? 4 : 3)
    print(Int((lat * 10_000).rounded()), Int((lon * 10_000).rounded()), radius, name, separator: "\t")
}
