---
name: receipt-pipeline
description: Arhitectura și regulile pipeline-ului de scanare a bonurilor (VisionKit → Vision OCR → Foundation Models @Generable → fallback heuristic → normalizare produse → potrivire cu tranzacții). Folosește-l pentru orice lucru legat de bonuri sau produse.
---

# Pipeline bonuri

```
VNDocumentCameraViewController ──▶ imagini
        │
        ▼
Vision RecognizeDocumentsRequest (iOS 26)  ──▶ text pe linii + structură (tabele)
        │
        ├── SystemLanguageModel disponibil? ──▶ LanguageModelSession.respond(generating: ParsedReceipt.self)
        │                                          (pe bucăți dacă bonul e lung)
        └── altfel ──▶ BudgetCore.ReceiptLineParser (heuristic)
        │
        ▼
ProductNormalizer (BudgetCore): „LAPTE ZUZU 1.5% 1L” → Product(canonical: „Lapte”, variant: „Zuzu 1,5% 1L”)
        │
        ▼
ReceiptReviewView (editabil) ──▶ salvare: Receipt + ReceiptItem[] + Product/PricePoint
        │
        ▼
Potrivire cu Transaction: aceeași zi ±1, total ±2%, comerciant normalizat egal → legare; altfel tranzacție nouă (source: receipt)
```

## Model @Generable
```swift
@Generable struct ParsedReceipt {
    @Guide(description: "Store name as printed at the top") var merchant: String
    @Guide(description: "Purchase date in ISO 8601 (yyyy-MM-dd)") var date: String?
    @Guide(description: "Grand total as printed, e.g. 45,99") var total: String
    var items: [ParsedItem]
}
@Generable struct ParsedItem {
    @Guide(description: "Product line text exactly as printed") var rawName: String
    var quantity: String?
    @Guide(description: "Line total as printed") var lineTotal: String
}
```
Sumele rămân **String** în modelul AI. Se parsează cu `AmountParser`, deci nu ne bazăm pe aritmetica modelului.

## Validare (obligatorie)
- Suma liniilor trebuie să fie egală cu totalul, cu o toleranță de 0,05 lei plus reducerile. Altfel bonul se marchează „necesită verificare”.
- Pe bonurile românești ignori liniile: `TVA`, `SUBTOTAL`, `TOTAL`, `NUMERAR`, `CARD`, `REST`, `BON FISCAL`, `CIF`, `NR. BON`.
- Discount-urile („REDUCERE”, valori negative) se atribuie produsului de deasupra.

## Bonuri românești (pentru fallback și teste)
- Formatul tipic al unei linii: `NUME PRODUS` și, pe rândul următor, `1.000 BUC x 7.99 = 7.99 B`. Litera finală e cota de TVA.
- Cantitate la kg: `0.512 KG x 12.99`.
- Testele folosesc **doar** texte OCR sintetice în cod sau în `Fixtures/Synthetic/`. Niciodată poze reale.

## Confidențialitate
- Imaginea se comprimă (HEIC, max 1600 px) și se salvează doar în containerul App Group. Se poate șterge din setări.
- Textul OCR nu se loghează niciodată.
