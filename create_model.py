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

def main(model_name, desc):

    load_dotenv()  # take environment variables from .env.

    client = MlflowClient()

    # Create a new model
    try:
        client.get_registered_model(model_name)
    except mlflow.exceptions.MlflowException as e:
        client.create_registered_model(model_name, description=desc)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Process model name, alias, source candidate ID, and folder name.")
    parser.add_argument('--name', type=str, required=True, help="Model Name (e.g., Loan_Prediction_RF)")
    parser.add_argument('--desc', type=str, nargs='?', const=1, default="Model Default Description", help="Model Description")

    args = parser.parse_args()
    main(args.name, args.desc)
