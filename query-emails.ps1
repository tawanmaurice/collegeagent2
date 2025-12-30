# query-emails.ps1
# Query DynamoDB for latest items and return only the email-related fields
# Uses file://eav.json for ExpressionAttributeValues

$ErrorActionPreference = "Stop"

# ====== CONFIG ======
$REGION = "us-east-1"
$TABLE  = "sga-cc-leadership-agent-mvp-leads"
$EAV_FILE = "file://eav.json"

# How many results
$LIMIT = 25

# Sort newest first (your SK has timestamp, so reverse order is newest-first)
$SCAN_FORWARD = $false

# ====== PROJECTION ======
# NOTE: We include ExpressionAttributeNames to avoid any reserved-word surprises
# You can add/remove fields any time.
$exprAttrNames = @"
{
  "#pk": "pk",
  "#sk": "sk",
  "#email": "email",
  "#name": "name",
  "#title": "title",
  "#org": "org",
  "#url": "url",
  "#created": "created_at",
  "#source": "source"
}
"@ | Set-Content -Encoding ascii -Path ".\ean.json"

$projection = "#pk, #sk, #email, #name, #title, #org, #url, #created, #source"

# ====== RUN QUERY ======
aws dynamodb query `
  --region $REGION `
  --table-name $TABLE `
  --key-condition-expression "#pk = :pk" `
  --expression-attribute-names file://ean.json `
  --expression-attribute-values $EAV_FILE `
  --projection-expression $projection `
  --limit $LIMIT `
  $(if ($SCAN_FORWARD) { "--scan-index-forward" } else { "--no-scan-index-forward" }) `
  --output json | Out-File -Encoding utf8 ".\emails_out.json"

Write-Host "Wrote results to .\emails_out.json"
Write-Host "Tip: open emails_out.json and search for `"email`""
