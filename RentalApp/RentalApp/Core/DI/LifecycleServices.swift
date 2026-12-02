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

    /// How Purr answers a tenant: emergencies, then the guide on the phone,
    /// then the server.
    func homeGuideAnswerer() -> HomeGuideAnswerer {
        HomeGuideAnswerer(repository: homeGuide, remote: homeGuideRemote)
    }

    /// The demo backend: seeded data, edits kept per workspace.
    static func inMemory() -> LifecycleServices {
        LifecycleServices(
            partners: InMemoryPartnerRepository(),
            publicLinks: InMemoryPublicLinkService(),
            homeGuide: InMemoryHomeGuideRepository(),
            homeGuideRemote: nil,
            conditionReports: InMemoryConditionReportRepository(),
            signatures: InMemorySignatureRepository()
        )
    }

    /// The real backend. RLS decides what each call may see.
    static func supabase(client: SupabaseClient) -> LifecycleServices {
        LifecycleServices(
            partners: SupabasePartnerRepository(client: client),
            publicLinks: SupabasePublicLinkService(
                client: client,
                pagesURL: SupabasePublicLinkService.configuredPagesURL()
            ),
            homeGuide: SupabaseHomeGuideRepository(client: client),
            homeGuideRemote: SupabaseHomeGuideAnswerer(client: client),
            conditionReports: SupabaseConditionReportRepository(client: client),
            signatures: SupabaseSignatureRepository(client: client)
        )
    }
}
