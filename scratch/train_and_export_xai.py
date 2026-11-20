import os
import json
import argparse
import tensorflow as tf
from tensorflow import keras
from tensorflow.keras import layers

def train_and_export(
    dataset_dir: str,
    output_dir: str = "assets/model",
    epochs: int = 20,
    batch_size: int = 32,
    learning_rate: float = 1e-4,
    fine_tune_epochs: int = 10,
):
    """
    Trains MobileNetV2 with transfer learning and exports:
      1. ecosort_xai.tflite: Dual-output TFLite model [predictions, last_conv_features]
      2. class_weights.json: [1280, num_classes] weights for instantaneous client-side Grad-CAM
      3. labels.txt: Class labels matching the directory order
    """
    os.makedirs(output_dir, exist_ok=True)
    img_size = (224, 224)

    print(f"\n📂 Loading dataset from '{dataset_dir}'...")
    train_ds = tf.keras.utils.image_dataset_from_directory(
        dataset_dir,
        validation_split=0.2,
        subset="training",
        seed=1337,
        image_size=img_size,
        batch_size=batch_size,
        label_mode="categorical",
    )
    val_ds = tf.keras.utils.image_dataset_from_directory(
        dataset_dir,
        validation_split=0.2,
        subset="validation",
        seed=1337,
        image_size=img_size,
        batch_size=batch_size,
        label_mode="categorical",
    )

    class_names = train_ds.class_names
    num_classes = len(class_names)
    print(f"✅ Found {num_classes} classes: {class_names}")

    # Save labels.txt
    labels_file = os.path.join(output_dir, "labels.txt")
    with open(labels_file, "w", encoding="utf-8") as f:
        for name in class_names:
            f.write(f"{name}\n")
    print(f"💾 Saved labels to: {labels_file}")

    # Aggressive Data Augmentation to prevent background and texture over-reliance
    data_augmentation = keras.Sequential(
        [
            layers.RandomFlip("horizontal_and_vertical"),
            layers.RandomRotation(0.2),
            layers.RandomZoom(0.2),
            layers.RandomContrast(0.2),
            layers.RandomBrightness(0.2),
            layers.RandomTranslation(0.1, 0.1),
        ],
        name="data_augmentation",
    )

    # Base MobileNetV2 with Rescaling built-in
    # Flutter sends raw [0, 255] float values. Rescaling converts [0, 255] -> [-1, 1]
    inputs = keras.Input(shape=(224, 224, 3), name="input_tensor")
    x = data_augmentation(inputs)
    x = layers.Rescaling(scale=1.0 / 127.5, offset=-1.0, name="rescaling")(x)

    base_model = tf.keras.applications.MobileNetV2(
        input_shape=(224, 224, 3),
        include_top=False,
        weights="imagenet",
    )
    base_model.trainable = False

    # Extract the last convolutional feature map (for Grad-CAM: shape [7, 7, 1280])
    last_conv_name = "out_relu"
    last_conv_layer = base_model.get_layer(last_conv_name)
    feature_extractor = keras.Model(
        inputs=base_model.input,
        outputs=last_conv_layer.output,
        name="mobilenetv2_features",
    )

    # Connect pipeline
    conv_features = feature_extractor(x)  # [None, 7, 7, 1280]

    # Classification Head
    gap = layers.GlobalAveragePooling2D(name="avg_pool")(conv_features)
    drop = layers.Dropout(0.3, name="top_dropout")(gap)
    predictions = layers.Dense(
        num_classes, activation="softmax", name="predictions"
    )(drop)

    # Standard training model
    train_model = keras.Model(inputs=inputs, outputs=predictions, name="ecosort_train")
    train_model.compile(
        optimizer=keras.optimizers.Adam(learning_rate=learning_rate),
        loss="categorical_crossentropy",
        metrics=["accuracy"],
    )

    print("\n🚀 Phase 1: Training top classification head...")
    AUTOTUNE = tf.data.AUTOTUNE
    train_ds_pref = train_ds.prefetch(buffer_size=AUTOTUNE)
    val_ds_pref = val_ds.prefetch(buffer_size=AUTOTUNE)

    train_model.fit(
        train_ds_pref,
        validation_data=val_ds_pref,
        epochs=epochs,
    )

    # Fine-tuning: unfreeze last 30 layers of base model
    if fine_tune_epochs > 0:
        print("\n🔧 Phase 2: Fine-tuning top layers of MobileNetV2...")
        base_model.trainable = True
        for layer in base_model.layers[:-30]:
            layer.trainable = False

        train_model.compile(
            optimizer=keras.optimizers.Adam(learning_rate=learning_rate * 0.1),
            loss="categorical_crossentropy",
            metrics=["accuracy"],
        )
        train_model.fit(
            train_ds_pref,
            validation_data=val_ds_pref,
            epochs=fine_tune_epochs,
        )

    # =========================================================================
    # EXPORT 1: Extract Dense Layer Weights for Client-Side Grad-CAM
    # =========================================================================
    print("\n📦 Exporting Grad-CAM Class Weights...")
    dense_layer = train_model.get_layer("predictions")
    weights, biases = dense_layer.get_weights()  # weights shape: [1280, num_classes]

    class_weights_dict = {
        "channels": int(weights.shape[0]),
        "classes": class_names,
        "weights": weights.tolist(),
        "biases": biases.tolist(),
    }
    weights_path = os.path.join(output_dir, "class_weights.json")
    with open(weights_path, "w", encoding="utf-8") as f:
        json.dump(class_weights_dict, f)
    print(f"✅ Saved class weights matrix to: {weights_path}")

    # =========================================================================
    # EXPORT 2: Dual-Output Inference Model [Predictions, Last_Conv_Features]
    # =========================================================================
    print("\n📦 Building Dual-Output Inference Model for Grad-CAM...")
    inf_inputs = keras.Input(shape=(224, 224, 3), name="image_input")
    # Inference does not run data augmentation
    inf_rescaled = layers.Rescaling(scale=1.0 / 127.5, offset=-1.0)(inf_inputs)
    inf_features = feature_extractor(inf_rescaled)  # [1, 7, 7, 1280]
    inf_gap = layers.GlobalAveragePooling2D()(inf_features)
    inf_preds = layers.Dense(num_classes, activation="softmax", name="pred_output")(
        inf_gap
    )
    # Set identical trained weights
    inf_preds.owner.get_layer("pred_output") if hasattr(inf_preds, "owner") else None
    train_model.get_layer("predictions")

    dual_output_model = keras.Model(
        inputs=inf_inputs,
        outputs=[inf_preds, inf_features],
        name="ecosort_dual_output",
    )
    # Copy trained weights
    dual_output_model.get_layer("pred_output").set_weights([weights, biases])

    keras_file = os.path.join(output_dir, "ecosort_xai.keras")
    dual_output_model.save(keras_file)
    print(f"✅ Saved Keras model to: {keras_file}")

    # Convert to TFLite
    print("\n🔄 Converting to unquantized dual-output TFLite model...")
    converter = tf.lite.TFLiteConverter.from_keras_model(dual_output_model)
    converter.optimizations = []  # unquantized for maximum precision
    tflite_model = converter.convert()

    tflite_path = os.path.join(output_dir, "ecosort_xai.tflite")
    with open(tflite_path, "wb") as f:
        f.write(tflite_model)
    print(f"🎉 Success! Exported dual-output model to: {tflite_path}")
    print("\nOutput details:")
    print("  - Output 0: Softmax probabilities [1, num_classes]")
    print("  - Output 1: Feature map activations [1, 7, 7, 1280]")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="EcoSort Model Training & Dual-Output XAI Export")
    parser.add_argument("--data", type=str, default="dataset", help="Path to dataset folder (containing class subfolders)")
    parser.add_argument("--epochs", type=int, default=15, help="Epochs for top head training")
    parser.add_argument("--fine_tune", type=int, default=10, help="Epochs for fine-tuning")
    parser.add_argument("--batch_size", type=int, default=32, help="Batch size")
    parser.add_argument("--out", type=str, default="c:\\Users\\Trisha\\ecokita\\EcoKita\\assets\\model", help="Output directory")

    args = parser.parse_args()

    if not os.path.exists(args.data):
        print(f"\n⚠️  Dataset directory '{args.data}' not found!")
        print("Please point --data to a folder with subdirectories for each category, e.g.:")
        print("  dataset/")
        print("    battery/")
        print("    cardboard/")
        print("    plastic/")
        print("    trash/")
    else:
        train_and_export(
            dataset_dir=args.data,
            output_dir=args.out,
            epochs=args.epochs,
            fine_tune_epochs=args.fine_tune,
            batch_size=args.batch_size,
        )
