import json
import boto3
import os
from datetime import datetime, timedelta
import logging

# Configure logging
logger = logging.getLogger()
logger.setLevel(logging.INFO)

# Initialize AWS clients
ec2 = boto3.client('ec2')
s3 = boto3.client('s3')
sns = boto3.client('sns')

def handler(event, context):
    """
    Lambda function to handle custom backup operations for n8n deployment
    """
    
    backup_bucket = os.environ.get('BACKUP_BUCKET')
    sns_topic_arn = os.environ.get('SNS_TOPIC_ARN')
    
    try:
        logger.info("Starting custom backup operation")
        
        # Get all volumes tagged for backup
        volumes = get_backup_volumes()
        
        if not volumes:
            logger.warning("No volumes found for backup")
            return {
                'statusCode': 200,
                'body': json.dumps('No volumes found for backup')
            }
        
        backup_results = []
        
        for volume in volumes:
            volume_id = volume['VolumeId']
            logger.info(f"Processing backup for volume: {volume_id}")
            
            try:
                # Create snapshot
                snapshot_result = create_volume_snapshot(volume_id)
                
                # Upload metadata to S3
                metadata_result = upload_backup_metadata(
                    backup_bucket, 
                    volume_id, 
                    snapshot_result
                )
                
                backup_results.append({
                    'volume_id': volume_id,
                    'snapshot_id': snapshot_result['SnapshotId'],
                    'status': 'success'
                })
                
                logger.info(f"Backup completed for volume {volume_id}")
                
            except Exception as e:
                logger.error(f"Backup failed for volume {volume_id}: {str(e)}")
                backup_results.append({
                    'volume_id': volume_id,
                    'status': 'failed',
                    'error': str(e)
                })
        
        # Send notification
        send_backup_notification(sns_topic_arn, backup_results)
        
        # Cleanup old snapshots
        cleanup_old_snapshots()
        
        return {
            'statusCode': 200,
            'body': json.dumps({
                'message': 'Backup operation completed',
                'results': backup_results
            })
        }
        
    except Exception as e:
        logger.error(f"Backup operation failed: {str(e)}")
        
        # Send failure notification
        if sns_topic_arn:
            sns.publish(
                TopicArn=sns_topic_arn,
                Subject='n8n Backup Operation Failed',
                Message=f'Custom backup operation failed: {str(e)}'
            )
        
        return {
            'statusCode': 500,
            'body': json.dumps(f'Backup operation failed: {str(e)}')
        }

def get_backup_volumes():
    """
    Get all EBS volumes tagged for backup
    """
    try:
        response = ec2.describe_volumes(
            Filters=[
                {
                    'Name': 'tag:BackupEnabled',
                    'Values': ['true']
                },
                {
                    'Name': 'state',
                    'Values': ['in-use']
                }
            ]
        )
        return response['Volumes']
    except Exception as e:
        logger.error(f"Failed to get backup volumes: {str(e)}")
        return []

def create_volume_snapshot(volume_id):
    """
    Create a snapshot of the specified volume
    """
    timestamp = datetime.now().strftime('%Y-%m-%d-%H-%M-%S')
    description = f"n8n-backup-{volume_id}-{timestamp}"
    
    response = ec2.create_snapshot(
        VolumeId=volume_id,
        Description=description,
        TagSpecifications=[
            {
                'ResourceType': 'snapshot',
                'Tags': [
                    {
                        'Key': 'Name',
                        'Value': description
                    },
                    {
                        'Key': 'BackupType',
                        'Value': 'automated'
                    },
                    {
                        'Key': 'SourceVolume',
                        'Value': volume_id
                    },
                    {
                        'Key': 'CreatedBy',
                        'Value': 'lambda-backup'
                    }
                ]
            }
        ]
    )
    
    logger.info(f"Created snapshot {response['SnapshotId']} for volume {volume_id}")
    return response

def upload_backup_metadata(bucket_name, volume_id, snapshot_result):
    """
    Upload backup metadata to S3
    """
    timestamp = datetime.now().isoformat()
    metadata = {
        'volume_id': volume_id,
        'snapshot_id': snapshot_result['SnapshotId'],
        'backup_time': timestamp,
        'backup_type': 'automated',
        'created_by': 'lambda-backup'
    }
    
    key = f"metadata/{volume_id}/{snapshot_result['SnapshotId']}.json"
    
    s3.put_object(
        Bucket=bucket_name,
        Key=key,
        Body=json.dumps(metadata, indent=2),
        ContentType='application/json'
    )
    
    logger.info(f"Uploaded metadata to s3://{bucket_name}/{key}")
    return metadata

def send_backup_notification(sns_topic_arn, backup_results):
    """
    Send backup completion notification via SNS
    """
    if not sns_topic_arn:
        return
    
    successful_backups = [r for r in backup_results if r['status'] == 'success']
    failed_backups = [r for r in backup_results if r['status'] == 'failed']
    
    subject = f"n8n Backup Report - {len(successful_backups)} Success, {len(failed_backups)} Failed"
    
    message_lines = [
        f"Backup operation completed at {datetime.now().isoformat()}",
        "",
        f"Summary:",
        f"- Successful backups: {len(successful_backups)}",
        f"- Failed backups: {len(failed_backups)}",
        ""
    ]
    
    if successful_backups:
        message_lines.append("Successful backups:")
        for backup in successful_backups:
            message_lines.append(f"  - Volume: {backup['volume_id']}, Snapshot: {backup['snapshot_id']}")
        message_lines.append("")
    
    if failed_backups:
        message_lines.append("Failed backups:")
        for backup in failed_backups:
            message_lines.append(f"  - Volume: {backup['volume_id']}, Error: {backup.get('error', 'Unknown error')}")
        message_lines.append("")
    
    message = "\n".join(message_lines)
    
    sns.publish(
        TopicArn=sns_topic_arn,
        Subject=subject,
        Message=message
    )
    
    logger.info("Backup notification sent")

def cleanup_old_snapshots():
    """
    Clean up snapshots older than retention period
    """
    try:
        # Get snapshots created by this backup system
        response = ec2.describe_snapshots(
            OwnerIds=['self'],
            Filters=[
                {
                    'Name': 'tag:CreatedBy',
                    'Values': ['lambda-backup']
                }
            ]
        )
        
        retention_date = datetime.now() - timedelta(days=30)  # 30 days retention
        
        for snapshot in response['Snapshots']:
            start_time = snapshot['StartTime'].replace(tzinfo=None)
            
            if start_time < retention_date:
                logger.info(f"Deleting old snapshot: {snapshot['SnapshotId']}")
                ec2.delete_snapshot(SnapshotId=snapshot['SnapshotId'])
        
    except Exception as e:
        logger.error(f"Failed to cleanup old snapshots: {str(e)}")