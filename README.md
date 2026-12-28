# API Otomat

iOS uygulamalarında API kullanım kurallarının sonlu otomatlarla modellenmesi ve çalışma zamanında doğrulanması. Hesaplama Teorisi dersi final projesi.

Uygulamanın ağ olayları (`login`, `request`, `unauthorized`, `refresh`, …) bir alfabenin sembolleri, olayların sırası bir kelimedir. Üç kural ayrı otomatlara dönüştürülür, çarpım otomatında birleştirilir ve URLSession trafiği bu otomatla canlı izlenir.

| Kural | İçerik | DFA |
|---|---|---|
| K1 Oturum | Oturum kapalıyken istek, retry ve refresh gönderilemez | 3 durum |
| K2 İstek yaşam döngüsü | Her istek tam bir sonuç alır | 4 durum |
| K3 Token yenileme | Retry için 401 sonrası başarılı refresh gerekir; en çok 2 retry, aynı anda tek refresh | 17 durum |
| Çarpım → minimal | | 94 → 23 durum |

<img src="docs/gorseller/uygulama-ihlal.png" width="260" alt="İhlal ekranı"> <img src="docs/gorseller/uygulama-otomatlar.png" width="260" alt="Otomat boyutları">

## Uygulamayı çalıştırma

Xcode 16 veya üstüyle `Uygulama/ApiOtomatDemo.xcodeproj` dosyasını açın, bir iPhone simülatörü seçip çalıştırın. Sunucu gerekmez; yanıtlar uygulama içindeki sahte sunucudan gelir.

## Testler ve deneyler

```bash
swift test
python3 tools/izler.py 1000 42 > izler.jsonl
swift run -c release deney kuram
swift run -c release deney siniflandir izler.jsonl
swift run -c release deney olcum
```

Ham çıktılar `sonuclar/` klasöründedir.

## Yapı

- `Sources/AutomataKit`: düzgün ifade, NFA-λ, DFA, çarpım, minimizasyon, eşdeğerlik
- `Sources/ProtocolMonitor`: `kurallar.json`, kural derleyicisi, parametrik izleyici, URLProtocol
- `Sources/DemoNetwork`: örnek istemci, sahte sunucu, sekiz senaryo
- `Sources/deney`: rapordaki tabloları üreten araç
- `Uygulama`: SwiftUI uygulaması
- `tools/izler.py`: iz üreteci ve otomat kullanmayan bağımsız denetleyici

## Kendi uygulamanızda kullanma

```swift
MonitoringURLProtocol.settings = .init(hub: .shared, forward: URLSession(configuration: .ephemeral))
configuration.protocolClasses = [MonitoringURLProtocol.self]
```

İstek kimliği `X-Request-ID`, tekrar sayısı `X-Retry-Attempt` başlığından okunur.
