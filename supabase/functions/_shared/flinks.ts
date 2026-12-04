// ============================================================================
//  Purrperty — Flinks (bank feeds)
// ============================================================================
//  Follows docs.flinks.com:
//    • Connect runs in Flinks' own page
//      (https://{instance}-iframe.private.fin.ag/v2/?authorizeToken=…), which
//      ends by redirecting to our redirectUrl with ?loginId=…&institution=….
//    • POST /v3/{customerId}/BankingServices/GenerateAuthorizeToken
//      (header flinks-auth-key: the secret key) → a token that lasts 15
//      minutes and is used once.
//    • POST …/Authorize (flinks-auth-key: an authorize token) with
//      { LoginId, MostRecentCached: true } → RequestId.
//    • POST …/GetAccountsDetail (x-api-key) with { RequestId,
//      WithTransactions, DaysOfTransactions } → 200, or 202
//      OPERATION_PENDING: poll GET …/GetAccountsDetailAsync/{RequestId}.
//    • DELETE …/DeleteCard/{loginId} (x-api-key) removes Flinks' copy.
//  Secrets: FLINKS_INSTANCE, FLINKS_CUSTOMER_ID, FLINKS_SECRET_KEY,
//  FLINKS_API_KEY, FLINKS_REDIRECT_URL; FLINKS_DEMO=true for the toolbox.
// ============================================================================

export interface FlinksConfig {
  instance: string;
  customerId: string;
  secretKey: string;
  apiKey: string;
  redirectUrl: string;
  demo: boolean;
}

export interface BankAccount {
  externalId: string;
  title: string | null;
  lastFour: string | null;
  category: string | null;
  currency: string | null;
  balance: number | null;
  transactions: BankTransaction[];
}

export interface BankTransaction {
  externalId: string;
  postedOn: string;       // YYYY-MM-DD
  description: string;
  debit: number | null;
  credit: number | null;
}

export class FlinksError extends Error {
  constructor(message: string, readonly status = 502) { super(message); }
}

export function flinksConfig(env: (name: string) => string | undefined = (n) => Deno.env.get(n)): FlinksConfig | null {
  const instance = env("FLINKS_INSTANCE"), customerId = env("FLINKS_CUSTOMER_ID");
  const secretKey = env("FLINKS_SECRET_KEY"), apiKey = env("FLINKS_API_KEY"), redirectUrl = env("FLINKS_REDIRECT_URL");
  if (!instance || !customerId || !secretKey || !apiKey || !redirectUrl) return null;
  if (!/^[a-z0-9-]{2,40}$/.test(instance) || !/^https:\/\//.test(redirectUrl)) return null;
  return { instance, customerId, secretKey, apiKey, redirectUrl, demo: env("FLINKS_DEMO") === "true" };
}

const DATE = /^\d{4}-\d{2}-\d{2}/;

export class Flinks {
  constructor(private readonly config: FlinksConfig, private readonly http: typeof fetch = fetch,
              private readonly sleep: (ms: number) => Promise<void> = (ms) => new Promise((r) => setTimeout(r, ms))) {}

  private url(path: string) {
    return `https://${this.config.instance}-api.private.fin.ag/v3/${this.config.customerId}/BankingServices/${path}`;
  }

  private async post(path: string, headers: Record<string, string>, body: unknown) {
    const res = await this.http(this.url(path), {
      method: "POST",
      headers: { "Content-Type": "application/json", Accept: "application/json", ...headers },
      body: JSON.stringify(body),
    });
    const json = await res.json().catch(() => ({})) as Record<string, unknown>;
    return { status: res.status, json };
  }

  async authorizeToken(): Promise<string> {
    const { status, json } = await this.post("GenerateAuthorizeToken", { "flinks-auth-key": this.config.secretKey }, {});
    const token = json.Token ?? json.token ?? json.AuthorizeToken;
    if (status !== 200 || typeof token !== "string") throw new FlinksError("Flinks didn't give a sign-in token.");
    return token;
  }

  /** Flinks' own page, where the landlord picks their bank and signs in. */
  async connectUrl(tag: string): Promise<string> {
    const token = await this.authorizeToken();
    const params = new URLSearchParams({
      authorizeToken: token, redirectUrl: this.config.redirectUrl, demo: String(this.config.demo),
      language: "en", daysOfTransactions: "Days365", withTransactions: "true", consentEnable: "true",
      accountSelectorEnable: "true", accountSelectorMultiple: "true", tag,
    });
    return `https://${this.config.instance}-iframe.private.fin.ag/v2/?${params}`;
  }

  /** Accounts and the last year of transactions for a login. */
  async accounts(loginId: string): Promise<{ institution: string | null; accounts: BankAccount[] }> {
    const token = await this.authorizeToken();
    const auth = await this.post("Authorize", { "flinks-auth-key": token }, { LoginId: loginId, MostRecentCached: true });
    if (auth.status === 203) throw new FlinksError("Your bank asked a security question. Reconnect the bank to answer it.", 409);
    const requestId = auth.json.RequestId;
    if (auth.status !== 200 || typeof requestId !== "string") throw new FlinksError("Flinks couldn't open that bank login.");

    let detail = await this.post("GetAccountsDetail", { "x-api-key": this.config.apiKey },
      { RequestId: requestId, WithTransactions: true, DaysOfTransactions: "Days365", WithAccountIdentity: false, WithKYC: false });
    // Still gathering: Flinks asks to poll every 10 seconds (up to 30 minutes;
    // here up to two minutes, then the landlord can sync again).
    for (let i = 0; detail.status === 202 && i < 12; i++) {
      await this.sleep(10_000);
      const res = await this.http(this.url(`GetAccountsDetailAsync/${encodeURIComponent(requestId)}`), {
        headers: { "x-api-key": this.config.apiKey, "Content-Type": "application/json", Accept: "application/json" },
      });
      detail = { status: res.status, json: await res.json().catch(() => ({})) as Record<string, unknown> };
    }
    if (detail.status === 202) throw new FlinksError("Your bank is still sending its data. Sync again in a few minutes.", 409);
    if (detail.status !== 200) throw new FlinksError("Flinks couldn't read the accounts.");
    return { institution: typeof detail.json.Institution === "string" ? detail.json.Institution : null,
             accounts: parseAccounts(detail.json.Accounts) };
  }

  async deleteLogin(loginId: string): Promise<void> {
    const res = await this.http(this.url(`DeleteCard/${encodeURIComponent(loginId)}`), {
      method: "DELETE", headers: { "x-api-key": this.config.apiKey, "Content-Type": "application/json" },
    });
    if (!res.ok) throw new FlinksError("Flinks didn't remove the bank login. Try again in a minute.");
  }
}

/** Keeps only what we store, in our shape. Anything odd is dropped. */
export function parseAccounts(raw: unknown): BankAccount[] {
  if (!Array.isArray(raw)) return [];
  return raw.flatMap((a) => {
    if (!a || typeof a !== "object" || typeof a.Id !== "string") return [];
    const number = (v: unknown) => (typeof v === "number" && Number.isFinite(v) ? Math.round(v * 100) / 100 : null);
    const last4 = typeof a.LastFourDigits === "string" ? a.LastFourDigits.replace(/\D/g, "").slice(-4)
      : typeof a.AccountNumber === "string" ? a.AccountNumber.replace(/\D/g, "").slice(-4) : "";
    const transactions = (Array.isArray(a.Transactions) ? a.Transactions : []).flatMap((t: Record<string, unknown>) => {
      if (!t || typeof t.Id !== "string" || typeof t.Date !== "string" || !DATE.test(t.Date)) return [];
      const debit = number(t.Debit), credit = number(t.Credit);
      if (debit === null && credit === null) return [];
      return [{ externalId: t.Id.slice(0, 120), postedOn: t.Date.slice(0, 10),
                description: String(t.Description ?? "").slice(0, 300), debit: debit && Math.abs(debit), credit: credit && Math.abs(credit) }];
    });
    return [{
      externalId: a.Id.slice(0, 120), title: typeof a.Title === "string" ? a.Title.slice(0, 120) : null,
      lastFour: last4 || null, category: typeof a.Category === "string" ? a.Category.slice(0, 40) : null,
      currency: typeof a.Currency === "string" && /^[A-Z]{3}$/.test(a.Currency) ? a.Currency : null,
      balance: number(a.Balance?.Current), transactions,
    }];
  });
}
