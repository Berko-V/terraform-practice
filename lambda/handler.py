import json
import os
import boto3
from datetime import datetime

TABLE_NAME = os.environ.get("TABLE_NAME", "devops-demo-table")
dynamodb = boto3.resource("dynamodb", endpoint_url=os.environ.get("DYNAMODB_ENDPOINT"))
table = dynamodb.Table(TABLE_NAME)

def handler(event, context):
    # Simple example: write a record to DynamoDB + return all items
    now = datetime.utcnow().isoformat()

    # Put an item
    table.put_item(Item={
        "pk": "request",
        "sk": now,
        "message": "Hello from Lambda via API Gateway + LocalStack + Terraform"
    })

    # Scan items
    response = table.scan()

    return {
        "statusCode": 200,
        "headers": {"Content-Type": "application/json"},
        "body": json.dumps({
            "message": "Lambda executed successfully",
            "items": response.get("Items", []),
        }),
    }
