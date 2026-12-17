// ============================================================
// Power Query (M): clean kirana-store-sales-raw.csv
// Home > Transform data > New source > Blank query > Advanced editor, then paste.
// Change the file path to where you saved the CSV.
// Raw file issues: 40 exact duplicate rows, three date formats in one column
// (YYYY-MM-DD, DD/MM/YYYY, D-Mon-YYYY), inconsistent city casing and spaces,
// blank discounts and payment modes, payment mode variants like "upi" and "Upi".
// ============================================================

let
    Source = Csv.Document (
        File.Contents ( "C:\data\kirana-store-sales-raw.csv" ),
        [ Delimiter = ",", Encoding = 65001, QuoteStyle = QuoteStyle.Csv ]
    ),
    Promoted = Table.PromoteHeaders ( Source, [ PromoteAllScalars = true ] ),

    // 1. Remove exact duplicate rows (all columns equal).
    Deduped = Table.Distinct ( Promoted ),

    // 2. Trim spaces and fix casing in text columns.
    Trimmed = Table.TransformColumns (
        Deduped,
        {
            { "store", Text.Trim, type text },
            { "city", each Text.Proper ( Text.Trim ( _ ) ), type text },
            { "category", Text.Trim, type text },
            { "product", Text.Trim, type text }
        }
    ),

    // 3. Standardize payment mode; blanks become "Unknown" so they stay visible in reports.
    Payment = Table.TransformColumns (
        Trimmed,
        {
            {
                "payment_mode",
                each
                    let t = Text.Upper ( Text.Trim ( _ ?? "" ) )
                    in if t = "UPI" then "UPI"
                       else if t = "CASH" then "Cash"
                       else if t = "CARD" then "Card"
                       else "Unknown",
                type text
            }
        }
    ),

    // 4. Parse three date formats into one date type.
    ParseDate = ( t as text ) as nullable date =>
        let
            s = Text.Trim ( t ),
            iso = try Date.FromText ( s, [ Format = "yyyy-MM-dd", Culture = "en-IN" ] ) otherwise null,
            dmy = try Date.FromText ( s, [ Format = "dd/MM/yyyy", Culture = "en-IN" ] ) otherwise null,
            dMon = try Date.FromText ( s, [ Format = "d-MMM-yyyy", Culture = "en-US" ] ) otherwise null
        in
            if iso <> null then iso else if dmy <> null then dmy else dMon,
    Dated = Table.TransformColumns ( Payment, { { "date", ParseDate, type date } } ),

    // 5. Blank discount means 0; set numeric types.
    Numbers = Table.TransformColumns (
        Dated,
        {
            { "qty", each Number.From ( _ ), Int64.Type },
            { "unit_price", each Number.From ( _ ), type number },
            { "discount", each if _ = null or Text.Trim ( Text.From ( _ ) ) = "" then 0 else Number.From ( _ ), type number }
        }
    ),

    // 6. Remove the duplicates that only appear after cleaning (same bill, different formatting).
    Final = Table.Distinct ( Numbers )
in
    Final
