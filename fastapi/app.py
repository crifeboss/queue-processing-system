from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

import boto3
import uuid
import os

app = FastAPI()

QUEUE_URL = os.environ["QUEUE_URL"]

sqs = boto3.client("sqs",region_name="us-east-2")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"]
)

@app.get("/")
def health():
    return {"status": "ok"}

@app.post("/create-job")
def create_job():

    job_id = str(uuid.uuid4())

    sqs.send_message(
        QueueUrl=QUEUE_URL,
        MessageBody=f'{{"job_id":"{job_id}"}}'
    )

    return {
        "job_id": job_id
    }