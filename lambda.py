import os
import json
import uuid
from datetime import datetime, timezone

import boto3

dynamodb = boto3.resource("dynamodb")


def lambda_handler(event, context):
    table_name = os.environ["TABLE_NAME"]
    project_name = os.environ.get("PROJECT_NAME", "unknown")

    table = dynamodb.Table(table_name)

    now = datetime.now(timezone.utc).isoformat()
    lead_id = str(uuid.uuid4())

    item = {
        "pk": "VERTICAL#sga_cc#",
        "sk": f"LEAD#{now}#{lead_id}",
        "created_at": now,
        "project": project_name,
        "source": "mvp-placeholder",
        "notes": "MVP run wrote this item to confirm Lambda+EventBridge+DynamoDB pipeline works",
        "raw_event": json.dumps(event)[:3500],
    }

    table.put_item(Item=item)

    return {
        "ok": True,
        "table": table_name,
        "wrote": {"pk": item["pk"], "sk": item["sk"]},
    }
