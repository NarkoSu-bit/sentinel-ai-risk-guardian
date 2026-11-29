"""Sentinel risk model: a small 2-layer MLP (5 inputs -> 8 tanh -> 1 sigmoid).

Pure numpy, no ML framework. The model reads five market/position features and
outputs a liquidation-risk score on a 0-100 scale. It is the only decision maker
in the Sentinel loop: a score at or above the threshold triggers on-chain
protection, a score below it does nothing.

Weights live in model/weights.json (trained by train.py on synthetic data).
"""
import json
import math
import os

import numpy as np

_DEFAULT_WEIGHTS = os.path.join(os.path.dirname(__file__), "model", "weights.json")


class RiskModel:
    def __init__(self, weights_path=None):
        path = weights_path or _DEFAULT_WEIGHTS
        with open(path) as f:
            w = json.load(f)
        self.W1 = np.array(w["W1"], dtype=float)  # (5, 8)
        self.b1 = np.array(w["b1"], dtype=float)  # (8,)
        self.W2 = np.array(w["W2"], dtype=float)  # (8,) or (8, 1)
        self.b2 = float(np.array(w["b2"], dtype=float).reshape(-1)[0])

    def predict_proba(self, features):
        """features: list/array of 5 floats in [0, 1]. Returns probability 0..1."""
        x = np.asarray(features, dtype=float).reshape(-1)
        if x.shape[0] != 5:
            raise ValueError("expected 5 features, got %d" % x.shape[0])
        h = np.tanh(x @ self.W1 + self.b1)
        z = float(h @ self.W2.reshape(-1) + self.b2)
        return 1.0 / (1.0 + math.exp(-z))

    def predict(self, features):
        """Returns the risk score on a 0-100 scale."""
        return self.predict_proba(features) * 100.0
