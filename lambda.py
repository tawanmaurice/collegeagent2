import json
import os
import time
import uuid
import re
import urllib.parse
import urllib.request
from datetime import datetime, timezone

import boto3

# -------------------------
# Config
# -------------------------
REGION = os.environ.get("REGION", "us-east-1")
TABLE_NAME = os.environ.get("TABLE_NAME")
PROJECT_NAME = os.environ.get("PROJECT_NAME")

GOOGLE_API_KEY = os.environ.get("GOOGLE_API_KEY")
GOOGLE_CSE_ID = os.environ.get("GOOGLE_CSE_ID")

EMAIL_REGEX = re.compile(
    r"[a-zA-Z0-9._%+-]+@(?:[a-zA-Z0-9-]+\.)+edu",
    re.IGNORECASE
)

FOLLOW_KEYWORDS = [
    "contact",
    "staff",
    "about",
    "activities",
    "student-life",
    "leadership",
    "involvement",
    "governance"
]

# -------------------------
# Agent definitions
# -------------------------
AGENTS = [
    {
        "name": "Large Universities",
        "pk": "VERTICAL#sga_university#",
        "queries": [
            "university student government association site:.edu",
            "university SGA contact site:.edu",
            "student government university site:.edu",
            "student activities office university site:.edu",
            "office of student life university site:.edu",
            "student leadership university site:.edu"
        ]
    },
    {
        "name": "Private Colleges",
        "pk": "VERTICAL#sga_private#",
        "queries": [
            "private college student government site:.edu",
            "private university SGA site:.edu",
            "liberal arts college student government site:.edu",
            "private college student life office site:.edu",
            "private college student leadership site:.edu"
        ]
    },
    {
        "name": "Student Activities / Leadership",
        "pk": "VERTICAL#student_activities#",
        "queries": [
            "student activities office site:.edu",
            "office of student involvement site:.edu",
            "student engagement office site:.edu",
            "campus leadership office site:.edu",
            "student life office site:.edu"
        ]
    }
]

dynamodb = boto3.resource("dynamodb", region_name=REGION)
table = dynamodb.Table(TABLE_NAME)

# -------------------------
# Helpers
# -------------------------
def fetch_url(url, timeout=8):
    try:
        req = urllib.request.Request(
            url,
            headers={"User-Agent": "Mozilla/5.0"}
        )
        with urllib.request.urlopen(req, timeout=timeout) as resp:
            if "text/html" not in resp.headers.get("Content-Type", ""):
                return ""
            return resp.read().decode("utf-8", errors="ignore")
    except Exception:
        return ""


def extract_emails(html):
    return list(set(m.group(0) for m in EMAIL_REGEX.finditer(html)))


def extract_internal_links(html, base_url):
    links = set()
    base = urllib.parse.urlparse(base_url).netloc
    for match in re.findall(r'href=["\'](.*?)["\']', html, re.IGNORECASE):
        href = match.strip()
        if not href or href.startswith("#"):
            continue
        full = urllib.parse.urljoin(base_url, href)
        parsed = urllib.parse.urlparse(full)
        if parsed.netloc == base:
            if any(k in full.lower() for k in FOLLOW_KEYWORDS):
                links.add(full)
    return list(links)


def google_search(query, max_results=5):
    q = urllib.parse.quote_plus(query)
    url = (
        "https://www.googleapis.com/customsearch/v1"
        f"?key={GOOGLE_API_KEY}"
        f"&cx={GOOGLE_CSE_ID}"
        f"&q={q}"
        f"&num={max_results}"
    )
    try:
        with urllib.request.urlopen(url, timeout=8) as resp:
            data = json.loads(resp.read())
            return data.get("items", [])
    except Exception:
        return []

# -------------------------
# Lambda Handler
# -------------------------
def lambda_handler(event, context):
    start = time.time()

    seen_urls = set()
    wrote = []
    sample = []
    emails_found = 0
    google_items = 0

    for agent in AGENTS:
        for query in agent["queries"]:
            results = google_search(query)
            google_items += len(results)

            for result in results:
                url = result.get("link")
                if not url or url in seen_urls:
                    continue
                seen_urls.add(url)

                html = fetch_url(url)
                emails = extract_emails(html)

                if not emails:
                    internal_links = extract_internal_links(html, url)
                    if internal_links:
                        html2 = fetch_url(internal_links[0])
                        emails = extract_emails(html2)

                domain = urllib.parse.urlparse(url).netloc.replace("www.", "")
                email_value = emails[0] if emails else ""

                if email_value:
                    emails_found += 1

                now = datetime.now(timezone.utc).isoformat()
                sk = f"LEAD#{now}#{uuid.uuid4()}"

                item = {
                    "pk": agent["pk"],
                    "sk": sk,
                    "created_at": now,
                    "project": PROJECT_NAME,
                    "agent": agent["name"],
                    "domain": domain,
                    "url": url,
                    "email": email_value,
                    "source": "google-cse"
                }

                table.put_item(Item=item)
                wrote.append({"pk": item["pk"], "sk": sk})

                if len(sample) < 5:
                    sample.append({
                        "agent": agent["name"],
                        "domain": domain,
                        "url": url,
                        "email": email_value
                    })

    return {
        "ok": True,
        "table": TABLE_NAME,
        "google_items": google_items,
        "emails_found": emails_found,
        "wrote": wrote[:10],
        "sample": sample,
        "elapsed_ms": int((time.time() - start) * 1000)
    }
