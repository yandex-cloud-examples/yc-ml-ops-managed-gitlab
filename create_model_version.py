import mlflow
import argparse
from dotenv import load_dotenv
import joblib
import pandas as pd
import numpy as np
import matplotlib.pyplot as plt
from sklearn.preprocessing import LabelEncoder
from sklearn.model_selection import train_test_split
from sklearn import metrics
from mlflow import MlflowClient
from dotenv import load_dotenv


def main(model_name, version, desc):

    load_dotenv()  # take environment variables from .env.

    client = MlflowClient()
    # Create a new model version
    try:
        tags = { "gitlab.version": version }
        client.create_model_version(model_name, version, tags=tags, description=desc)
    except mlflow.exceptions.MlflowException as e:
        print(e)
        return


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Process model name, alias, source candidate ID, and folder name.")
    parser.add_argument('--name', type=str, required=True, help="Model Name (e.g., Loan_Prediction_Model)")
    parser.add_argument('--version', type=str, required=True, help="Version (e.g., 1.0.0, 2.1.0)")
    parser.add_argument('--desc', type=str, nargs='?', const=1, default="Model Version Default Description", help="Model Version Description")

    args = parser.parse_args()
    main(args.name, args.version, args.desc)
