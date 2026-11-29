import BudgetCore
import Foundation

/// Mesaje de eroare în română pentru operațiile de gestionare (categorii și comercianți).
enum ManageErrorText {
    static func message(for error: Error) -> String {
        if let e = error as? CategoryValidationError { return message(for: e) }
        if let e = error as? CategoryStoreError { return message(for: e) }
        if let e = error as? MerchantStoreError { return message(for: e) }
        return String(localized: "A apărut o eroare neașteptată. Încearcă din nou.")
    }

    static func message(for error: CategoryValidationError) -> String {
        switch error {
        case .emptyName:
            String(localized: "Numele nu poate fi gol.")
        case .nameTooLong:
            String(localized: "Numele poate avea cel mult \(CategoryHierarchy.maxNameLength) de caractere.")
        case .duplicateName:
            String(localized: "Există deja o categorie cu acest nume în același grup.")
        case .parentNotFound:
            String(localized: "Categoria părinte nu mai există.")
        case .parentIsChild:
            String(localized: "O subcategorie nu poate avea la rândul ei subcategorii.")
        case .selfParent:
            String(localized: "O categorie nu poate fi propriul ei părinte.")
        case .wouldOrphanChildrenDepth:
            String(localized: "Categoria are subcategorii, deci nu poate deveni subcategorie.")
        }
    }

    static func message(for error: CategoryStoreError) -> String {
        switch error {
        case .parentNotFound:
            String(localized: "Categoria părinte nu mai există.")
        case .invalidReassignmentTarget:
            String(localized: "Categoria aleasă pentru mutarea tranzacțiilor nu este validă.")
        }
    }

    static func message(for error: MerchantStoreError) -> String {
        switch error {
        case .invalidName:
            String(localized: "Numele trebuie să aibă între 1 și 60 de caractere.")
        case .duplicateName:
            String(localized: "Există deja un comerciant cu acest nume.")
        case .categoryNotFound:
            String(localized: "Categoria aleasă nu mai există.")
        case .cannotMergeIntoSelf:
            String(localized: "Un comerciant nu poate fi unit cu el însuși.")
        }
    }
}
