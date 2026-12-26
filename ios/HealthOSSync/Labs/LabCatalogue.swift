import Foundation

/// The common blood markers by the names labs print (BIOMARKERS in shared/labs.ts), only to say, while a result is typed,
/// which one it will join. The server does the matching that counts; nothing here is sent.
struct LabCatalogue: Equatable {
    let key: String
    let name: String
    /// The units it's printed in, the usual one first.
    let units: [String]
    let synonyms: [String]

    /// What's said under a marker's name as it's typed; nil before there's a name.
    static func hint(_ name: String, panel: String) -> String? {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        if let known = match(name, panel: panel) {
            return known.name == name.trimmingCharacters(in: .whitespacesAndNewlines) ? "A marker healthOS knows" : "Read as \(known.name)"
        }
        return "Kept as printed" + (specimen(name, panel).map { ", as a \($0) result" } ?? "")
    }

    /// The marker a printed name is, never one from urine or stool, and never a partial match: "Free testosterone" isn't
    /// total testosterone.
    static func match(_ name: String, panel: String) -> LabCatalogue? {
        let n = normal(name)
        guard !n.isEmpty, specimen(name, panel) == nil else { return nil }
        return byName[n] ?? byLoose[loose(n)]
    }

    /// The sample a result is from when it isn't blood, from its panel or its name.
    static func specimen(_ name: String, _ panel: String) -> String? {
        let n = " \(normal(name)) ", p = " \(normal(panel)) "
        func has(_ text: String, _ words: [String]) -> Bool { words.contains { text.contains(" \($0) ") } }
        if has(p, ["urine", "urinalysis", "urinary", "ua", "u a", "microscopic", "microscopy", "dipstick"]) || has(n, ["urine", "urinalysis", "urinary"]) { return "urine" }
        let stool = ["stool", "fecal", "faecal", "feces", "faeces"]
        return has(p, stool) || has(n, stool) ? "stool" : nil
    }

    /// Lower case, accents and punctuation gone: "Vitamin D, 25-Hydroxy" is "vitamin d 25 hydroxy".
    static func normal(_ s: String) -> String {
        s.replacingOccurrences(of: "µ", with: "u").replacingOccurrences(of: "μ", with: "u").decomposedStringWithCompatibilityMapping.lowercased()
            .unicodeScalars.split { !("a"..."z").contains($0) && !("0"..."9").contains($0) }.map(String.init).joined(separator: " ")
    }

    private static let filler: Set<String> = ["serum", "plasma", "blood", "whole", "level", "levels", "test", "result", "total", "calc", "calculated", "measured"]
    private static let spelling = ["chol": "cholesterol", "vit": "vitamin", "haemoglobin": "hemoglobin", "haematocrit": "hematocrit", "oestradiol": "estradiol"]

    /// Without the words that don't change which marker it is ("Glucose, Serum").
    private static func loose(_ normal: String) -> String {
        normal.split(separator: " ").map { spelling[String($0)] ?? String($0) }.filter { !filler.contains($0) }.joined(separator: " ")
    }

    private static let byName = index { $0 }
    private static let byLoose = index(loose)

    private static func index(_ key: (String) -> String) -> [String: LabCatalogue] {
        Dictionary(all.flatMap { marker in ([marker.name] + marker.synonyms).map { (key(normal($0)), marker) } }.filter { !$0.0.isEmpty }) { first, _ in first }
    }

    static let all: [LabCatalogue] = [
        LabCatalogue(key: "total_cholesterol", name: "Total cholesterol", units: ["mg/dL", "mmol/L"],
                     synonyms: ["Total cholesterol", "Cholesterol", "Cholesterol, Total", "Cholesterol Total", "TC", "T. Cholesterol"]),
        LabCatalogue(key: "ldl", name: "LDL cholesterol", units: ["mg/dL", "mmol/L"],
                     synonyms: ["LDL", "LDL-C", "LDL Cholesterol", "LDL-Cholesterol", "LDL Chol Calc (NIH)", "LDL Cholesterol Calc", "LDL Calculated", "LDL Chol", "LDL Direct", "Low density lipoprotein", "Low-density lipoprotein cholesterol"]),
        LabCatalogue(key: "hdl", name: "HDL cholesterol", units: ["mg/dL", "mmol/L"],
                     synonyms: ["HDL", "HDL-C", "HDL Cholesterol", "HDL-Cholesterol", "HDL Chol", "High density lipoprotein", "High-density lipoprotein cholesterol"]),
        LabCatalogue(key: "triglycerides", name: "Triglycerides", units: ["mg/dL", "mmol/L"],
                     synonyms: ["Triglycerides", "Triglyceride", "TG", "Trig", "Trigs"]),
        LabCatalogue(key: "non_hdl", name: "Non-HDL cholesterol", units: ["mg/dL", "mmol/L"],
                     synonyms: ["Non-HDL cholesterol", "Non HDL Cholesterol", "Non-HDL-C", "Non-HDL", "Non HDL Chol"]),
        LabCatalogue(key: "apob", name: "Apolipoprotein B", units: ["mg/dL", "g/L"],
                     synonyms: ["ApoB", "Apo B", "Apolipoprotein B", "Apolipoprotein B-100", "Apo B-100", "Apolipoprotein B100"]),
        LabCatalogue(key: "lpa", name: "Lipoprotein(a)", units: ["nmol/L"],
                     synonyms: ["Lp(a)", "Lipoprotein(a)", "Lipoprotein (a)", "Lipoprotein a", "LPA", "Lp a"]),
        LabCatalogue(key: "hba1c", name: "HbA1c", units: ["%", "mmol/mol"],
                     synonyms: ["HbA1c", "Hb A1c", "A1c", "Hemoglobin A1c", "Hemoglobin A1C", "Haemoglobin A1c", "HgbA1c", "Hgb A1c", "Glycated hemoglobin", "Glycohemoglobin", "Glycosylated hemoglobin", "Glycated haemoglobin"]),
        LabCatalogue(key: "glucose", name: "Glucose", units: ["mg/dL", "mmol/L"],
                     synonyms: ["Glucose", "Fasting glucose", "Glucose, Fasting", "Glucose Fasting", "Fasting blood glucose", "Fasting plasma glucose", "FBG", "FPG", "Blood glucose", "Glucose, Serum"]),
        LabCatalogue(key: "insulin", name: "Insulin", units: ["uIU/mL", "pmol/L"],
                     synonyms: ["Insulin", "Fasting insulin", "Insulin, Fasting", "Insulin Fasting", "Insulin, Serum"]),
        LabCatalogue(key: "vitamin_d", name: "Vitamin D (25-OH)", units: ["ng/mL", "nmol/L"],
                     synonyms: ["Vitamin D", "25-OH Vitamin D", "Vitamin D, 25-Hydroxy", "Vitamin D, 25-Hydroxy, Total", "25(OH)D", "25-Hydroxyvitamin D", "25-Hydroxy Vitamin D", "25 Hydroxy Vitamin D", "Vitamin D 25-OH", "Vitamin D, 25-OH, Total", "Vitamin D3 (25-OH)", "25 OH Vit D", "25-OH-D", "Calcidiol"]),
        LabCatalogue(key: "b12", name: "Vitamin B12", units: ["pg/mL", "pmol/L"],
                     synonyms: ["Vitamin B12", "Vitamin B-12", "B12", "B-12", "Cobalamin", "Cyanocobalamin", "Vit B12"]),
        LabCatalogue(key: "folate", name: "Folate", units: ["ng/mL", "nmol/L"],
                     synonyms: ["Folate", "Folic acid", "Serum folate", "Folate, Serum"]),
        LabCatalogue(key: "ferritin", name: "Ferritin", units: ["ng/mL"],
                     synonyms: ["Ferritin", "Serum ferritin", "Ferritin, Serum"]),
        LabCatalogue(key: "iron", name: "Iron", units: ["ug/dL", "umol/L"],
                     synonyms: ["Iron", "Iron, Total", "Iron Total", "Serum iron", "Iron, Serum", "Fe"]),
        LabCatalogue(key: "magnesium", name: "Magnesium", units: ["mg/dL", "mmol/L", "mEq/L"],
                     synonyms: ["Magnesium", "Mg", "Serum magnesium", "Magnesium, Serum"]),
        LabCatalogue(key: "tsh", name: "TSH", units: ["mIU/L"],
                     synonyms: ["TSH", "Thyroid stimulating hormone", "Thyroid-stimulating hormone", "Thyrotropin", "TSH, 3rd generation", "TSH 3rd Generation", "TSH, Ultrasensitive", "TSH Ultrasensitive", "TSH, High Sensitivity"]),
        LabCatalogue(key: "free_t4", name: "Free T4", units: ["ng/dL", "pmol/L"],
                     synonyms: ["Free T4", "T4, Free", "T4 Free", "FT4", "Free thyroxine", "Thyroxine, Free", "T4, Free (Direct)", "Free T4 (Direct)", "Thyroxine (T4) Free, Direct", "Free T4, Direct"]),
        LabCatalogue(key: "free_t3", name: "Free T3", units: ["pg/mL", "pmol/L"],
                     synonyms: ["Free T3", "T3, Free", "T3 Free", "FT3", "Free triiodothyronine", "Triiodothyronine, Free", "Triiodothyronine (T3), Free", "Free T3, Serum"]),
        LabCatalogue(key: "testosterone", name: "Testosterone (total)", units: ["ng/dL", "nmol/L"],
                     synonyms: ["Testosterone", "Testosterone, Total", "Testosterone Total", "Total testosterone", "Testosterone, Serum", "Testosterone, Total, LC/MS", "Testosterone, Total, MS", "Testosterone, Total, Immunoassay"]),
        LabCatalogue(key: "estradiol", name: "Estradiol", units: ["pg/mL", "pmol/L"],
                     synonyms: ["Estradiol", "Oestradiol", "E2", "Estradiol, Serum", "Estradiol, Sensitive", "Estradiol, Ultrasensitive", "Estradiol (E2)"]),
        LabCatalogue(key: "cortisol_am", name: "Cortisol (morning)", units: ["ug/dL", "nmol/L"],
                     synonyms: ["Cortisol, AM", "Cortisol AM", "AM Cortisol", "Morning cortisol", "Cortisol - AM", "Cortisol, A.M.", "Cortisol (morning)", "Cortisol, Morning"]),
        LabCatalogue(key: "hs_crp", name: "hs-CRP", units: ["mg/L", "mg/dL"],
                     synonyms: ["hs-CRP", "hsCRP", "hs CRP", "High sensitivity CRP", "High-sensitivity CRP", "CRP, High Sensitivity", "C-Reactive Protein, High Sensitivity", "High-sensitivity C-reactive protein", "C-Reactive Protein, Cardiac", "Cardio CRP", "CRP, hs"]),
        LabCatalogue(key: "hemoglobin", name: "Hemoglobin", units: ["g/dL", "g/L"],
                     synonyms: ["Hemoglobin", "Haemoglobin", "Hgb", "Hb"]),
        LabCatalogue(key: "hematocrit", name: "Hematocrit", units: ["%", "L/L"],
                     synonyms: ["Hematocrit", "Haematocrit", "Hct", "PCV", "Packed cell volume"]),
        LabCatalogue(key: "wbc", name: "White blood cells", units: ["10^3/uL"],
                     synonyms: ["WBC", "WBC Count", "White blood cells", "White blood cell count", "White Blood Cell (WBC) Count", "Leukocytes", "Leukocyte count", "Total WBC"]),
        LabCatalogue(key: "rbc", name: "Red blood cells", units: ["10^6/uL"],
                     synonyms: ["RBC", "RBC Count", "Red blood cells", "Red blood cell count", "Red Blood Cell (RBC) Count", "Erythrocytes", "Erythrocyte count"]),
        LabCatalogue(key: "platelets", name: "Platelets", units: ["10^3/uL"],
                     synonyms: ["Platelets", "Platelet count", "Platelet Count", "PLT", "Thrombocytes"]),
        LabCatalogue(key: "alt", name: "ALT", units: ["U/L"],
                     synonyms: ["ALT", "ALT (SGPT)", "SGPT", "Alanine aminotransferase", "Alanine transaminase", "ALAT", "GPT"]),
        LabCatalogue(key: "ast", name: "AST", units: ["U/L"],
                     synonyms: ["AST", "AST (SGOT)", "SGOT", "Aspartate aminotransferase", "Aspartate transaminase", "ASAT", "GOT"]),
        LabCatalogue(key: "creatinine", name: "Creatinine", units: ["mg/dL", "umol/L"],
                     synonyms: ["Creatinine", "Serum creatinine", "Creatinine, Serum", "Creat", "CREA"]),
        LabCatalogue(key: "egfr", name: "eGFR", units: ["mL/min/1.73m2"],
                     synonyms: ["eGFR", "GFR, Estimated", "Estimated GFR", "eGFR (CKD-EPI)", "eGFR CKD-EPI", "Estimated glomerular filtration rate", "Glomerular filtration rate, estimated", "eGFR If NonAfricn Am", "eGFR Non-Afr. American"]),
        LabCatalogue(key: "bun", name: "Urea nitrogen (BUN)", units: ["mg/dL", "mmol/L"],
                     synonyms: ["BUN", "Blood urea nitrogen", "Urea nitrogen", "Urea Nitrogen (BUN)", "Urea Nitrogen, Blood"]),
        LabCatalogue(key: "uric_acid", name: "Uric acid", units: ["mg/dL", "umol/L"],
                     synonyms: ["Uric acid", "Urate", "Uric Acid, Serum", "Serum uric acid"]),
        LabCatalogue(key: "sodium", name: "Sodium", units: ["mmol/L", "mEq/L"],
                     synonyms: ["Sodium", "Na", "Serum sodium", "Sodium, Serum"]),
        LabCatalogue(key: "potassium", name: "Potassium", units: ["mmol/L", "mEq/L"],
                     synonyms: ["Potassium", "K", "Serum potassium", "Potassium, Serum"]),
        LabCatalogue(key: "calcium", name: "Calcium", units: ["mg/dL", "mmol/L", "mEq/L"],
                     synonyms: ["Calcium", "Ca", "Calcium, Total", "Total calcium", "Calcium, Serum"]),
    ]
}
