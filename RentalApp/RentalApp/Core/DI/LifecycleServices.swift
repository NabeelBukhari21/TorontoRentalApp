//
//  LifecycleServices.swift
//  RentalApp (Purrperty)
//
//  Core/DI — Everything from finding a tenant to tax time: partners,
//  share links, and (as round 2 lands, step by step) listings, leads,
//  showings, applications, screening, leases, e-signatures, condition
//  reports, Home Guides and accounting.
//
//  One bundle rather than forty more parameters on `AppContainer.init`.
//  Each graph builds it in one line: `.inMemory()` or
//  `.supabase(client:)`.
//
//  Share links point at the static pages in `web/pages/` (Info.plist
//  `PURRPERTY_PAGES_URL`), which call the `public-pages` Edge Function.
//

import Foundation
import Supabase

@MainActor
struct LifecycleServices {

    let partners: PartnerRepositoryProtocol
    let publicLinks: PublicLinkServiceProtocol
    let homeGuide: HomeGuideRepositoryProtocol
    /// Purr's AI answers, from the server. Nil on the demo backend.
    let homeGuideRemote: HomeGuideRemoteAnswering?
    let conditionReports: ConditionReportRepositoryProtocol
    let signatures: SignatureRepositoryProtocol
    let listings: ListingRepositoryProtocol
    let leads: LeadRepositoryProtocol
    let showings: ShowingRepositoryProtocol
    let applications: ApplicationRepositoryProtocol
    let screening: ScreeningRepositoryProtocol
    let accounting: AccountingRepositoryProtocol
    let proAccounting: ProAccountingRepositoryProtocol
    let onlinePayments: OnlinePaymentRepositoryProtocol
    let rentReporting: RentReportingRepositoryProtocol
    let insurance: InsuranceRepositoryProtocol
    let vendorWork: VendorWorkRepositoryProtocol
    /// The live team repository; nil on the demo, where the container
    /// builds one from the profile and the plan.
    let makeTeam: (@MainActor (PublicLinkServiceProtocol) -> TeamRepositoryProtocol)?
    /// True on the live backend. The demo writes listings from a template:
    /// its offline AI only returns placeholder text.
    let isLive: Bool

    /// Who writes a listing's words: the AI on the live backend (falling
    /// back to the template), the template on the demo.
    func listingWriter(ai: AIServiceProtocol) -> ListingWriting {
        isLive ? AIListingWriter(ai: ai) : TemplateListingWriter()
    }

    /// How Purr answers a tenant: emergencies, then the guide on the phone,
    /// then the server.
    func homeGuideAnswerer() -> HomeGuideAnswerer {
        HomeGuideAnswerer(repository: homeGuide, remote: homeGuideRemote)
    }

    /// The demo backend: seeded data, edits kept per workspace.
    /// `payments`: the container's own, so income follows the rent roll.
    static func inMemory(payments: PaymentRepositoryProtocol) -> LifecycleServices {
        let listings = InMemoryListingRepository()
        let leads = InMemoryLeadRepository(listings: listings)
        let publicLinks = InMemoryPublicLinkService()
        let applications = InMemoryApplicationRepository(listings: listings, leads: leads, links: publicLinks)
        let accounting = InMemoryAccountingRepository(payments: payments)
        return LifecycleServices(
            partners: InMemoryPartnerRepository(),
            publicLinks: publicLinks,
            homeGuide: InMemoryHomeGuideRepository(),
            homeGuideRemote: nil,
            conditionReports: InMemoryConditionReportRepository(),
            signatures: InMemorySignatureRepository(),
            listings: listings,
            leads: leads,
            showings: InMemoryShowingRepository(listings: listings, leads: leads),
            applications: applications,
            screening: InMemoryScreeningRepository(applications: applications),
            accounting: accounting,
            proAccounting: InMemoryProAccountingRepository(accounting: accounting),
            onlinePayments: InMemoryOnlinePaymentRepository(payments: payments),
            rentReporting: InMemoryRentReportingRepository(),
            insurance: InMemoryInsuranceRepository(),
            vendorWork: InMemoryVendorWorkRepository(accounting: accounting),
            makeTeam: nil,
            isLive: false
        )
    }

    /// The real backend. RLS decides what each call may see.
    /// `projectURL`: the Supabase project URL (the client keeps its own
    /// private), for addresses served by Edge Functions.
    static func supabase(client: SupabaseClient, projectURL: URL) -> LifecycleServices {
        let pagesURL = SupabasePublicLinkService.configuredPagesURL()
        return LifecycleServices(
            partners: SupabasePartnerRepository(client: client),
            publicLinks: SupabasePublicLinkService(client: client, pagesURL: pagesURL),
            homeGuide: SupabaseHomeGuideRepository(client: client),
            homeGuideRemote: SupabaseHomeGuideAnswerer(client: client),
            conditionReports: SupabaseConditionReportRepository(client: client),
            signatures: SupabaseSignatureRepository(client: client),
            listings: SupabaseListingRepository(client: client, functionsURL: projectURL.appending(path: "functions/v1")),
            leads: SupabaseLeadRepository(client: client),
            showings: SupabaseShowingRepository(client: client),
            applications: SupabaseApplicationRepository(client: client, pagesURL: pagesURL),
            screening: SupabaseScreeningRepository(client: client),
            accounting: SupabaseAccountingRepository(client: client),
            proAccounting: SupabaseProAccountingRepository(client: client),
            onlinePayments: SupabaseOnlinePaymentRepository(client: client),
            rentReporting: SupabaseRentReportingRepository(client: client),
            insurance: SupabaseInsuranceRepository(client: client),
            vendorWork: SupabaseVendorWorkRepository(client: client),
            makeTeam: { SupabaseTeamRepository(client: client, publicLinks: $0) },
            isLive: true
        )
    }
}
