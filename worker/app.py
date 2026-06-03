import json
import os
import time
import threading
from datetime import datetime, UTC

import boto3
from PIL import Image, ImageDraw

QUEUE_URL = os.environ["QUEUE_URL"]
BUCKET_NAME = os.environ["BUCKET_NAME"]
TABLE_NAME = os.environ["TABLE_NAME"]

print("Worker starting...", flush=True)
print(f"QUEUE_URL={QUEUE_URL}", flush=True)
print(f"BUCKET_NAME={BUCKET_NAME}", flush=True)
print(f"TABLE_NAME={TABLE_NAME}", flush=True)

sqs = boto3.client("sqs")
s3 = boto3.client("s3")
dynamodb = boto3.client("dynamodb")

# --------------------------------------------------
# Visibility Timeout Configuration
# --------------------------------------------------

VISIBILITY_TIMEOUT = 120
HEARTBEAT_INTERVAL = 60

# --------------------------------------------------
# Visibility Timeout Heartbeat
# --------------------------------------------------

def extend_visibility(receipt_handle, timeout=60):
    sqs.change_message_visibility(
        QueueUrl=QUEUE_URL,
        ReceiptHandle=receipt_handle,
        VisibilityTimeout=VISIBILITY_TIMEOUT
    )

    print(
        f"[heartbeat] visibility extended by {VISIBILITY_TIMEOUT}s",
        flush=True
    )


def visibility_heartbeat(receipt_handle, stop_event):

    while not stop_event.wait(HEARTBEAT_INTERVAL):

        try:

            extend_visibility(receipt_handle)

        except Exception as e:

            print(
                f"[heartbeat stopped] {e}",
                flush=True
            )

            break


# --------------------------------------------------
# DynamoDB Lock
# --------------------------------------------------

def acquire_lock(job_id):

    try:

        dynamodb.put_item(
            TableName=TABLE_NAME,
            Item={
                "job_id": {"S": job_id},
                "status": {"S": "processing"},
                "created_at": {
                    "S": datetime.now(UTC).isoformat()
                }
            },
            ConditionExpression="attribute_not_exists(job_id)"
        )

        return True

    except dynamodb.exceptions.ConditionalCheckFailedException:

        print(
            f"Job already processed: {job_id}",
            flush=True
        )

        return False


# --------------------------------------------------
# Image Generation
# --------------------------------------------------

def generate_image(job_id):

    file_name = f"/tmp/{job_id}.png"

    image = Image.new(
        "RGB",
        (600, 300),
        color="white"
    )

    draw = ImageDraw.Draw(image)

    draw.text(
        (50, 100),
        f"Image Job\n{job_id}",
        fill="black"
    )

    image.save(file_name)

    return file_name


# --------------------------------------------------
# S3 Upload
# --------------------------------------------------

def upload_to_s3(job_id, file_path):

    key = f"generated/{job_id}.png"

    s3.upload_file(
        file_path,
        BUCKET_NAME,
        key
    )

    return key


# --------------------------------------------------
# DynamoDB Update
# --------------------------------------------------

def mark_completed(job_id, s3_key):

    dynamodb.update_item(
        TableName=TABLE_NAME,
        Key={
            "job_id": {"S": job_id}
        },
        UpdateExpression="""
        SET #s = :s,
            processed_at = :p,
            s3_path = :path
        """,
        ExpressionAttributeNames={
            "#s": "status"
        },
        ExpressionAttributeValues={
            ":s": {"S": "completed"},
            ":p": {
                "S": datetime.now(UTC).isoformat()
            },
            ":path": {"S": s3_key}
        }
    )


# --------------------------------------------------
# Main Loop
# --------------------------------------------------

while True:

    print("Polling SQS...", flush=True)

    response = sqs.receive_message(
        QueueUrl=QUEUE_URL,
        MaxNumberOfMessages=1,
        WaitTimeSeconds=20,
        AttributeNames=[
            "ApproximateReceiveCount"
        ]
    )

    messages = response.get("Messages", [])

    if not messages:
        continue

    message = messages[0]

    print(
        json.dumps(message, indent=2),
        flush=True
    )

    receipt_handle = message["ReceiptHandle"]

    receive_count = int(
        message["Attributes"]["ApproximateReceiveCount"]
    )

    stop_event = threading.Event()

    heartbeat_thread = threading.Thread(
        target=visibility_heartbeat,
        args=(receipt_handle, stop_event),
        daemon=True
    )

    try:

        body = json.loads(
            message["Body"]
        )

        job_id = body["job_id"]

        print(
            f"Processing job={job_id} "
            f"attempt={receive_count}",
            flush=True
        )

        # --------------------------------------------------
        # Start heartbeat
        # --------------------------------------------------

        heartbeat_thread.start()

        # --------------------------------------------------
        # Duplicate protection
        # --------------------------------------------------

        if not acquire_lock(job_id):

            sqs.delete_message(
                QueueUrl=QUEUE_URL,
                ReceiptHandle=receipt_handle
            )

            stop_event.set()
            heartbeat_thread.join(timeout=1)

            continue

        # --------------------------------------------------
        # Simulated failure
        # --------------------------------------------------

        if body.get("fail", False):

            raise Exception(
                "Simulated failure"
            )

        # --------------------------------------------------
        # Process image
        # --------------------------------------------------

        file_path = generate_image(job_id)

        s3_key = upload_to_s3(
            job_id,
            file_path
        )

        mark_completed(
            job_id,
            s3_key
        )

        # --------------------------------------------------
        # Success
        # --------------------------------------------------

        sqs.delete_message(
            QueueUrl=QUEUE_URL,
            ReceiptHandle=receipt_handle
        )

        stop_event.set()
        heartbeat_thread.join(timeout=1)

        print(
            f"Completed {job_id}",
            flush=True
        )

    except Exception as e:

        stop_event.set()

        if heartbeat_thread.is_alive():
            heartbeat_thread.join(timeout=1)

        print(
            f"Failed: {e}",
            flush=True
        )

        #
        # IMPORTANT:
        # Do NOT delete the message.
        #
        # SQS retry mechanism will retry.
        # After maxReceiveCount, SQS moves it to DLQ.
        #

        continue