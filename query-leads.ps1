# query-leads.ps1
# Query newest SGA-CC leads and return ONLY selected fields (incl. email)
# Uses file://eav.json and aliases reserved words (domain)

$ErrorActionPreference = "Stop"

$REGION = "us-east-1"
$TABLE  = "sga-cc-leadership-agent-mvp-leads"
$PK     = "VERTICAL#sga_cc#"

# Ensure eav.json exists (Expression Attribute Values)
# eav.json content should be:
# { ":pk": { "S": "VERTICAL#sga_cc#" } }

aws dynamodb query `
  --region $REGION `
  --table-name $TABLE `
  --key-condition-expression "pk = :pk" `
  --expression-attribute-values file://eav.json `
  --expression-attribute-names '{"#d":"domain","#e":"email","#u":"url","#c":"created_at"}' `
  --projection-expression "sk,#c,#d,#u,#e" `
  --no-scan-index-forward `
  --limit 20 `
  --query "Items[*].{sk:sk.S, created_at:#c.S, domain:#d.S, url:#u.S, email:#e.S}" `
  --output json
