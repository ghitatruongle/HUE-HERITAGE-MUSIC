import logging
import re
import threading
import time
from typing import Optional, Tuple

from ..config import settings

logger = logging.getLogger(__name__)
_warned_missing_dns = False

try:
    import dns.exception
    import dns.resolver
except Exception:
    dns = None

LOCAL_PART_RE = re.compile(r"^[A-Za-z0-9._%+\-]+$")
LABEL_RE = re.compile(r"^[a-z0-9](?:[a-z0-9\-]{0,61}[a-z0-9])?$")
TLD_RE = re.compile(r"^(?:[a-z]{2,24}|xn--[a-z0-9]{2,59})$")
IPV4_RE = re.compile(r"^\d{1,3}(?:\.\d{1,3}){3}$")

RESERVED_DOMAINS = frozenset({
    "localhost",
    "example.com",
    "example.net",
    "example.org",
    "example.edu",
    "test.com",
    "test.net",
    "test.org",
    "invalid.com",
    "fake.com",
    "fakeemail.com",
    "no-email.local",
    "localdomain",
})

RESERVED_TLDS = frozenset({
    "local",
    "localhost",
    "internal",
    "invalid",
    "test",
    "example",
    "lan",
    "home",
    "arpa",
    "corp",
    "localdomain",
})

TYPO_DOMAINS = frozenset({
    "gmal.com",
    "gmial.com",
    "gamil.com",
    "gnail.com",
    "gmai.com",
    "gimail.com",
    "gmaill.com",
    "gmail.con",
    "gmail.cm",
    "gmail.co",
    "gmail.om",
    "gmail.cmo",
    "gmail.comm",
    "gmail.vn",
    "gmail.com.vn",
    "gamil.com.vn",
    "yaho.com",
    "yahho.com",
    "yahoo.con",
    "yahoo.cm",
    "hotmial.com",
    "hotmal.com",
    "hotmai.com",
    "hotamil.com",
    "hotmail.con",
    "outlok.com",
    "outllok.com",
    "outlook.con",
    "outlook.cm",
    "iclod.com",
    "icoud.com",
    "icloud.con",
})

DISPOSABLE_DOMAINS = frozenset({
    "0-mail.com",
    "0815.ru",
    "10mail.org",
    "10minutemail.co.uk",
    "10minutemail.com",
    "10minutemail.de",
    "10minutemail.net",
    "10minutemail.org",
    "10minmail.com",
    "20minutemail.com",
    "20minutemail.it",
    "33mail.com",
    "anonbox.net",
    "anonymbox.com",
    "binkmail.com",
    "bobmail.info",
    "brefmail.com",
    "burnermail.io",
    "byom.de",
    "chammy.info",
    "crazymailing.com",
    "deadaddress.com",
    "despam.it",
    "devnullmail.com",
    "discard.email",
    "discardmail.com",
    "discardmail.de",
    "disposable.com",
    "disposableaddress.com",
    "disposableemailaddresses.com",
    "disposableinbox.com",
    "dispose.it",
    "dispostable.com",
    "dodgeit.com",
    "dodgit.com",
    "dontreg.com",
    "dropmail.me",
    "dumpmail.de",
    "e4ward.com",
    "email60.com",
    "emaildienst.de",
    "emailigo.de",
    "emailinfive.com",
    "emailmiser.com",
    "emailondeck.com",
    "emailproxsy.com",
    "emailsensei.com",
    "emailtemporanea.com",
    "emailtemporanea.net",
    "emailtemporar.ro",
    "emailtemporario.com.br",
    "emailthe.net",
    "emailtmp.com",
    "emailwarden.com",
    "emailx.at.hm",
    "emailxfer.com",
    "emz.net",
    "fakeinbox.com",
    "fakeinformation.com",
    "fakemail.fr",
    "fakemailgenerator.com",
    "fastacura.com",
    "filzmail.com",
    "fizmail.com",
    "frapmail.com",
    "garliclife.com",
    "get1mail.com",
    "get2mail.fr",
    "getairmail.com",
    "getmails.eu",
    "getnada.com",
    "getonemail.com",
    "getonemail.net",
    "ghosttexter.de",
    "grr.la",
    "guerrillamail.biz",
    "guerrillamail.com",
    "guerrillamail.de",
    "guerrillamail.info",
    "guerrillamail.net",
    "guerrillamail.org",
    "guerrillamailblock.com",
    "harakirimail.com",
    "hatespam.org",
    "hidemail.de",
    "hmamail.com",
    "hochsitze.com",
    "hulapla.de",
    "ieatspam.eu",
    "ieatspam.info",
    "imails.info",
    "inboxalias.com",
    "inboxclean.com",
    "inboxclean.org",
    "inboxkitten.com",
    "incognitomail.com",
    "incognitomail.net",
    "incognitomail.org",
    "insorg-mail.info",
    "instant-mail.de",
    "ipoo.org",
    "irish2me.com",
    "jetable.com",
    "jetable.fr.nf",
    "jetable.net",
    "jetable.org",
    "jnxjn.com",
    "junk1e.com",
    "kasmail.com",
    "keepmymail.com",
    "killmail.com",
    "killmail.net",
    "klzlk.com",
    "kurzepost.de",
    "letthemeatspam.com",
    "lhsdv.com",
    "lifebyfood.com",
    "link2mail.net",
    "litedrop.com",
    "lol.ovpn.to",
    "lookugly.com",
    "lopl.co.cc",
    "lortemail.dk",
    "lr78.com",
    "m4ilweb.info",
    "maboard.com",
    "mail-filter.com",
    "mail-temp.com",
    "mail-temporaire.fr",
    "mail.by",
    "mail.mezimages.net",
    "mail2rss.org",
    "mail333.com",
    "mail4trash.com",
    "mailbidon.com",
    "mailblocks.com",
    "mailcatch.com",
    "maildrop.cc",
    "maildx.com",
    "maileater.com",
    "mailexpire.com",
    "mailfa.tk",
    "mailforspam.com",
    "mailfreeonline.com",
    "mailguard.me",
    "mailin8r.com",
    "mailinater.com",
    "mailinator.com",
    "mailinator.net",
    "mailinator.org",
    "mailinator2.com",
    "mailincubator.com",
    "mailismagic.com",
    "mailmate.com",
    "mailme.ir",
    "mailme.lv",
    "mailmetrash.com",
    "mailmoat.com",
    "mailnator.com",
    "mailnesia.com",
    "mailnull.com",
    "mailpick.biz",
    "mailproxsy.com",
    "mailquack.com",
    "mailrock.biz",
    "mailsac.com",
    "mailscrap.com",
    "mailshell.com",
    "mailsiphon.com",
    "mailslite.com",
    "mailtemp.info",
    "mailtothis.com",
    "mailtrash.net",
    "mailtv.net",
    "mailtv.tv",
    "mailzilla.com",
    "mailzilla.org",
    "makemetheking.com",
    "mbx.cc",
    "mega.zik.dj",
    "meinspamschutz.de",
    "meltmail.com",
    "messagebeamer.de",
    "mierdamail.com",
    "mintemail.com",
    "minutemail.com",
    "moakt.cc",
    "moakt.co",
    "moakt.com",
    "moakt.ws",
    "mohmal.com",
    "mohmal.im",
    "mohmal.in",
    "mohmal.tech",
    "moncourrier.fr.nf",
    "monemail.fr.nf",
    "monmail.fr.nf",
    "mt2009.com",
    "mt2014.com",
    "mx0.wwwnew.eu",
    "mycleaninbox.net",
    "mypartyclip.de",
    "myphantomemail.com",
    "myspaceinc.com",
    "myspaceinc.net",
    "myspaceinc.org",
    "myspacepimpedup.com",
    "myspamless.com",
    "mytemp.email",
    "mytempemail.com",
    "mytrashmail.com",
    "nada.email",
    "nada.ltd",
    "neomailbox.com",
    "nepwk.com",
    "nervmich.net",
    "nervtmich.net",
    "netmails.com",
    "netmails.net",
    "netzidiot.de",
    "neverbox.com",
    "no-spam.ws",
    "nobulk.com",
    "noclickemail.com",
    "nogmailspam.info",
    "nomail.xl.cx",
    "nomail2me.com",
    "nomorespamemails.com",
    "nospam.ze.tc",
    "nospam4.us",
    "nospamfor.us",
    "nospamthanks.info",
    "notmailinator.com",
    "nowmymail.com",
    "nurfuerspam.de",
    "nus.edu.sg.invalid",
    "nwldx.com",
    "objectmail.com",
    "obobbo.com",
    "oneoffemail.com",
    "onewaymail.com",
    "online.ms",
    "oopi.org",
    "ordinaryamerican.net",
    "otherinbox.com",
    "ourklips.com",
    "outlawspam.com",
    "ovpn.to",
    "owlpic.com",
    "pancakemail.com",
    "pimpedupmyspace.com",
    "pjjkp.com",
    "politikerclub.de",
    "poofy.org",
    "pookmail.com",
    "privacy.net",
    "proxymail.eu",
    "prtnx.com",
    "punkass.com",
    "putthisinyourspamdatabase.com",
    "quickinbox.com",
    "rcpt.at",
    "recode.me",
    "recursor.net",
    "regbypass.com",
    "rmqkr.net",
    "rppkn.com",
    "rtrtr.com",
    "s0ny.net",
    "safe-mail.net",
    "safersignup.de",
    "safetymail.info",
    "safetypost.de",
    "sandelf.de",
    "saynotospams.com",
    "selfdestructingmail.com",
    "sendspamhere.com",
    "sharklasers.com",
    "shiftmail.com",
    "shitmail.me",
    "shortmail.net",
    "sibmail.com",
    "skeefmail.com",
    "slaskpost.se",
    "slopsbox.com",
    "smellfear.com",
    "snakemail.com",
    "sneakemail.com",
    "sofimail.com",
    "sofort-mail.de",
    "sogetthis.com",
    "soodonims.com",
    "spam.la",
    "spam.su",
    "spam4.me",
    "spamavert.com",
    "spambob.com",
    "spambob.net",
    "spambob.org",
    "spambog.com",
    "spambog.de",
    "spambog.ru",
    "spambox.info",
    "spambox.irishspringrealty.com",
    "spambox.us",
    "spamcannon.com",
    "spamcannon.net",
    "spamcero.com",
    "spamcon.org",
    "spamcorptastic.com",
    "spamcowboy.com",
    "spamcowboy.net",
    "spamcowboy.org",
    "spamday.com",
    "spamex.com",
    "spamfree24.com",
    "spamfree24.de",
    "spamfree24.eu",
    "spamfree24.info",
    "spamfree24.net",
    "spamfree24.org",
    "spamgourmet.com",
    "spamgourmet.net",
    "spamgourmet.org",
    "spamherelots.com",
    "spamhereplease.com",
    "spamhole.com",
    "spamify.com",
    "spaminator.de",
    "spamkill.info",
    "spaml.com",
    "spaml.de",
    "spammotel.com",
    "spamobox.com",
    "spamoff.de",
    "spamslicer.com",
    "spamspot.com",
    "spamthis.co.uk",
    "spamthisplease.com",
    "spamtrail.com",
    "speed.1s.fr",
    "supergreatmail.com",
    "supermailer.jp",
    "suremail.info",
    "teewars.org",
    "teleworm.com",
    "teleworm.us",
    "temp-mail.io",
    "temp-mail.org",
    "temp-mail.ru",
    "temp.emeraldwebmail.com",
    "tempail.com",
    "tempalias.com",
    "tempe-mail.com",
    "tempemail.biz",
    "tempemail.co.za",
    "tempemail.com",
    "tempemail.net",
    "tempinbox.co.uk",
    "tempinbox.com",
    "tempmail.co",
    "tempmail.com",
    "tempmail.de",
    "tempmail.eu",
    "tempmail.it",
    "tempmail.net",
    "tempmail.org",
    "tempmail.plus",
    "tempmail2.com",
    "tempmaildemo.com",
    "tempmailer.com",
    "tempmailer.de",
    "tempmailo.com",
    "tempomail.fr",
    "temporarily.de",
    "temporarioemail.com.br",
    "temporaryemail.net",
    "temporaryemail.us",
    "temporaryforwarding.com",
    "temporaryinbox.com",
    "tempr.email",
    "thanksnospam.info",
    "thankyou2010.com",
    "thisisnotmyrealemail.com",
    "throwawayemailaddress.com",
    "throwawaymail.com",
    "tilien.com",
    "tmail.ws",
    "tmailinator.com",
    "tmailor.com",
    "tradermail.info",
    "trash-amil.com",
    "trash-mail.at",
    "trash-mail.com",
    "trash-mail.de",
    "trash2009.com",
    "trashdevil.com",
    "trashdevil.de",
    "trashemail.de",
    "trashmail.at",
    "trashmail.com",
    "trashmail.de",
    "trashmail.me",
    "trashmail.net",
    "trashmail.org",
    "trashmail.ws",
    "trashmailer.com",
    "trashymail.com",
    "trashymail.net",
    "trillianpro.com",
    "turual.com",
    "twinmail.de",
    "tyldd.com",
    "uggsrock.com",
    "upliftnow.com",
    "uplipht.com",
    "venompen.com",
    "veryrealemail.com",
    "viditag.com",
    "viewcastmedia.com",
    "viewcastmedia.net",
    "viewcastmedia.org",
    "webm4il.info",
    "wegwerfadresse.de",
    "wegwerfemail.de",
    "wegwerfmail.de",
    "wegwerfmail.net",
    "wegwerfmail.org",
    "wetrainbayarea.com",
    "wetrainbayarea.org",
    "wh4f.org",
    "whyspam.me",
    "willselfdestruct.com",
    "winemaven.info",
    "wronghead.com",
    "wuzup.net",
    "wuzupmail.net",
    "www.e4ward.com",
    "www.gishpuppy.com",
    "www.mailinator.com",
    "wwwnew.eu",
    "xagloo.com",
    "xemaps.com",
    "xents.com",
    "xmaily.com",
    "xoxy.net",
    "yep.it",
    "yogamaven.com",
    "yopmail.com",
    "yopmail.fr",
    "yopmail.net",
    "yuurok.com",
    "zehnminutenmail.de",
    "zippymail.info",
    "zoaxe.com",
    "zoemail.org",
})

_DNS_CACHE_MAX = 2048
_DNS_POS_TTL = 600.0
_DNS_NEG_TTL = 120.0
_dns_cache: dict[str, Tuple[str, float]] = {}
_dns_cache_lock = threading.Lock()


class EmailValidationError(ValueError):
    def __init__(self, detail: str):
        super().__init__(detail)
        self.detail = detail


def clear_dns_cache() -> None:
    with _dns_cache_lock:
        _dns_cache.clear()


def _matches_domain_set(domain: str, domain_set: frozenset[str]) -> bool:
    parts = domain.split(".")
    for idx in range(len(parts) - 1):
        candidate = ".".join(parts[idx:])
        if candidate in domain_set:
            return True
    return False


def _query_mx_records(domain: str, timeout: float) -> str:
    global _warned_missing_dns
    if dns is None:
        if not _warned_missing_dns:
            logger.warning("dnspython not installed; skipping MX lookup")
            _warned_missing_dns = True
        return "ok"

    def _run(nameservers: Optional[list[str]], budget: float) -> str:
        resolver = dns.resolver.Resolver(configure=(nameservers is None))
        if nameservers:
            resolver.nameservers = nameservers
        resolver.timeout = min(budget, 1.5)
        resolver.lifetime = budget
        answers = resolver.resolve(domain, "MX")
        has_real_mx = False
        for rdata in answers:
            exchange = str(rdata.exchange).strip().rstrip(".").lower()
            if not exchange:
                continue
            if exchange == "localhost" or exchange.endswith(".local") or exchange.endswith(".invalid"):
                continue
            has_real_mx = True
            break
        return "ok" if has_real_mx else "no_mx"

    first_budget = max(0.5, min(timeout, 2.0))
    try:
        return _run(None, first_budget)
    except (dns.resolver.NXDOMAIN, dns.resolver.NoAnswer, dns.resolver.YXDOMAIN):
        return "no_mx"
    except (dns.resolver.NoNameservers, dns.exception.Timeout, OSError):
        fallback_budget = max(0.5, min(timeout, 1.5))
        try:
            return _run(["1.1.1.1", "8.8.8.8"], fallback_budget)
        except (dns.resolver.NXDOMAIN, dns.resolver.NoAnswer, dns.resolver.YXDOMAIN):
            return "no_mx"
        except Exception:
            return "dns_error"
    except Exception:
        return "dns_error"


def _check_domain_mx(domain: str, timeout: float) -> str:
    now = time.monotonic()
    with _dns_cache_lock:
        cached = _dns_cache.get(domain)
        if cached is not None and cached[1] > now:
            return cached[0]

    status = _query_mx_records(domain, timeout)
    if status in ("ok", "no_mx"):
        ttl = _DNS_POS_TTL if status == "ok" else _DNS_NEG_TTL
    else:
        ttl = max(1.0, float(getattr(settings, "email_dns_error_cache_ttl", 20.0)))
    with _dns_cache_lock:
        if len(_dns_cache) >= _DNS_CACHE_MAX:
            expired = [k for k, (_, exp) in _dns_cache.items() if exp <= now]
            for k in expired:
                _dns_cache.pop(k, None)
            if len(_dns_cache) >= _DNS_CACHE_MAX:
                for k in list(_dns_cache.keys())[: _DNS_CACHE_MAX // 4]:
                    _dns_cache.pop(k, None)
        _dns_cache[domain] = (status, now + ttl)
    return status


def validate_real_email(
    raw_email: str,
    *,
    strict: Optional[bool] = None,
    verify_dns: Optional[bool] = None,
    dns_timeout: Optional[float] = None,
) -> str:
    if not isinstance(raw_email, str):
        raise EmailValidationError("invalid email address")
    email = raw_email.strip().lower()
    if not email or len(email) > 254 or any(ord(ch) < 33 or ord(ch) == 127 for ch in email):
        raise EmailValidationError("invalid email address")
    if email.count("@") != 1:
        raise EmailValidationError("invalid email address")

    local, raw_domain = email.split("@", 1)
    if not local or len(local) > 64 or local.startswith(".") or local.endswith(".") or ".." in local:
        raise EmailValidationError("invalid email address")
    if not LOCAL_PART_RE.fullmatch(local):
        raise EmailValidationError("invalid email address")

    if not raw_domain or raw_domain.startswith("[") or raw_domain.endswith("]") or ".." in raw_domain:
        raise EmailValidationError("invalid email address")
    try:
        domain = raw_domain.encode("idna").decode("ascii").lower()
    except Exception:
        raise EmailValidationError("invalid email address")

    if len(domain) > 253 or "." not in domain or IPV4_RE.fullmatch(domain):
        raise EmailValidationError("invalid email address")

    labels = domain.split(".")
    if any(not LABEL_RE.fullmatch(lb) for lb in labels):
        raise EmailValidationError("invalid email address")
    tld = labels[-1]
    if not TLD_RE.fullmatch(tld):
        raise EmailValidationError("invalid email address")

    normalized = f"{local}@{domain}"

    use_strict = settings.email_verify_strict if strict is None else strict
    if not use_strict:
        return normalized

    if tld in RESERVED_TLDS or domain in RESERVED_DOMAINS or _matches_domain_set(domain, RESERVED_DOMAINS):
        raise EmailValidationError("reserved email domain is not allowed")

    if domain in TYPO_DOMAINS:
        raise EmailValidationError("email domain looks mistyped")

    if domain in DISPOSABLE_DOMAINS or _matches_domain_set(domain, DISPOSABLE_DOMAINS):
        raise EmailValidationError("disposable email domain is not allowed")

    use_dns = settings.email_verify_dns if verify_dns is None else verify_dns
    if use_dns:
        timeout = settings.email_dns_timeout if dns_timeout is None else dns_timeout
        mx_status = _check_domain_mx(domain, max(0.5, float(timeout)))
        if mx_status == "no_mx":
            raise EmailValidationError("email domain cannot receive mail")
        if mx_status != "ok":
            if bool(getattr(settings, "email_dns_fail_open", False)):
                logger.warning("email MX lookup transient failure for %s; fail-open allowed", domain)
            else:
                raise EmailValidationError("email domain verification failed")

    return normalized
