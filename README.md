# EcoKita

**EcoKita** is a mobile environmental sustainability ecosystem designed to promote smart community recycling and structured waste segregation through modern technology.

The app serves as a digital home for eco-conscious individuals, allowing users to automatically identify trash types, track personal disposal habits, coordinate with waste collection haulers, and locate recycling facilities on a map.

---

## About the Project

Many households struggle with proper waste segregation and disposal due to confusion over material recycling rules and a lack of accessible collection options. 

EcoKita bridges this gap by introducing **EcoSort**, an embedded edge-AI camera scanner that instantly tells users how to categorize their trash, alongside an integrated local mapping and hauler platform that connects communities with active waste collection services.

---

# Features

## EcoSort Scanner
- Real-time waste classification using the phone's camera
- Instant material identification from 10 distinct garbage types
- Automatic environmental action group mapping (e.g., Recyclable, Hazardous)

## Local Map Tracker
- Pinpoint and discover nearby recycling drop-off hubs and centers
- View real-time locations of neighborhood waste bin facilities
- Navigate efficiently to proper disposal sites using geographical mapping

## Hauler Coordination
- Schedule and book garbage pickups with local waste haulers
- Monitor hauler availability and collection schedules
- Request specialty disposal services for large or hazardous waste items

## Analytics Dashboard
- View historical disposal metrics and trends
- Access structured daily, weekly, and monthly statistical data
- Monitor recycling frequencies via visual charts

## Gamified Rewards
- Built-in EcoPoints system to incentivize recycling
- Earn +10 EcoPoints for every successfully logged waste scan
- Track total accumulated rewards on a personalized counter

## User Profiles
- Personalized user accounts and session data
- Showcase user recycling achievements and collected points
- Manage scanned logs and booking histories

---

## Project Objectives

- Promote smart community recycling through mobile technology
- Eliminate segregation confusion with automated material identification
- Bridge the gap between residents and waste haulers for seamless collection
- Create an engaging learning environment for local ecological sustainability
- Build a community habits tracker centered around zero-waste culture

---

## System Architecture

### Frontend
- Flutter
- Dart

### Machine Learning
- TensorFlow / Keras (Python Training)
- TensorFlow Lite (Mobile Execution File)

### Plugins & Libraries
- tflite_flutter (Inference Engine)
- camera (Hardware Stream Controller)
- image (Pixel Tensor Processing)
- google_maps_flutter (Geospatial Mapping & Viewports)

### Version Control
- Git
- GitHub

---

## Technology Stack

| Technology | Purpose |
|------------|----------|
| Flutter | Cross-platform mobile development |
| Dart | Application programming language |
| TensorFlow Lite | Edge AI model serialization and deployment |
| tflite_flutter | Mobile machine learning inference engine |
| Google Maps API | Location rendering, route tracking, and geolocating |
| SQLite / Local DB | Transaction history cache, bookings, and point tracking |
| Git | Version control |
| GitHub | Repository management |

---

## Application Modules

### Core AI Scanner (EcoSort)
- Real-time Camera Feed Interface
- Tensor Processing & Model Inference Loop
- Dynamic Confidence Score Overlay

### Mapping & Hauling System
- Interactive Local Map Hub
- Hauler Pickup Scheduling Manager
- Geolocation Routing Tracker

### Data Analytics
- Daily-to-Monthly Telemetry Tracker
- Frequency Bar Graphs
- Disposal Logs Aggregator

### Rewards Engine
- Score Evaluation Handler
- Point Ledger Service
- EcoPoints Tally Interface

### User Profile
- Personal Recycling Summary
- Accumulated Rewards Ledger
- Active Pickup Bookings Index

---

## Installation

### Prerequisites

- Flutter SDK
- Dart SDK
- Google Maps API Credentials / Token Config
- Android Studio or VS Code
- A physical Android/iOS smartphone (for camera and GPS testing)

### Clone the Repository

```bash
git clone [https://github.com/threeshameh/EcoKita.git] (https://github.com/threeshameh/EcoKita.git)

```

```

```
