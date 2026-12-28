import Foundation

let arguments = Array(CommandLine.arguments.dropFirst())
switch arguments.first {
case "kuram": try theory()
case "siniflandir" where arguments.count == 2: try classify(path: arguments[1])
case "olcum": try benchmark()
default:
    print("""
    Kullanım:
      deney kuram                 otomat boyutları ve durum patlaması
      deney siniflandir <dosya>   tools/izler.py çıktısını sınıflandırır
      deney olcum                 süre ve bellek (release derlemesiyle çalıştırın)
    """)
}
