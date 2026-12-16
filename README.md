# AgriShield — Parametric Crop Insurance & Autonomous AI Platform on Salesforce

![Salesforce API](https://img.shields.io/badge/Salesforce_API-v62.0-00A1E0?logo=salesforce)
![Agentforce](https://img.shields.io/badge/Salesforce-Agentforce_%26_Prompt_Builder-032D60)
![Apex & LWC](https://img.shields.io/badge/Stack-Apex_%7C_LWC_%7C_REST_API-1589EE)
![Weather Telemetry](https://img.shields.io/badge/Telemetry-Open--Meteo_API-2E844A)

**AgriShield** is an end-to-end parametric crop insurance and automated payout platform built natively on Salesforce. Traditional indemnity crop insurance requires months of manual field loss assessments before farmers receive relief. AgriShield replaces manual claims processing with real-time meteorological telemetry from the **Open-Meteo API**, automated Apex threshold-breach triggers, idempotent **REST UPI payout webhooks**, a **Lightning Web Component (LWC)** operations console, **Einstein Prompt Builder** risk summaries, and an autonomous **Agentforce Field Advisor**.

---

## System Architecture

```mermaid
flowchart LR
    subgraph External["External APIs & Payment Gateways"]
        OM["Open-Meteo Weather API<br/>(Daily Max Temp, Rainfall, Wind)"]
        UPI["UPI Payment Gateway<br/>(Inbound REST Webhook)"]
    end

    subgraph Salesforce["Salesforce Core & Automation"]
        BATCH["DailyWeatherBatch<br/>(Scheduled Apex Callout)"]
        WLOG["Weather_Log__c<br/>& Parametric Trigger"]
        CLAIM["Payout_Claim__c<br/>& Insurance_Policy__c"]
        REST["PayoutWebhookService<br/>(@RestResource Idempotent API)"]
        LOG["Integration_Log__c<br/>(Audit & Error Telemetry)"]
    end

    subgraph Experience["UI & Generative AI Layer"]
        LWC["AgriShield Command Center<br/>(LWC Operations Dashboard)"]
        PB["Prompt Builder (GPT-4o mini)<br/>Generate Claim Risk Brief"]
        AGENT["Agentforce: AgriShield Field Advisor<br/>(@InvocableMethod Apex Action)"]
    end

    OM <-->|"HTTP GET Callout"| BATCH
    BATCH --> WLOG
    BATCH --> LOG
    WLOG -->|"Threshold Breach<br/>(e.g., Heatwave > 42.0°C)"| CLAIM
    CLAIM <--> LWC
    UPI <-->|"GET / POST JSON"| REST
    REST --> CLAIM
    CLAIM --> PB
    AGENT <-->|"AgriShieldAgentActions"| CLAIM
    AGENT <-->|"Live Weather Briefing"| OM
```

---

## Parametric Data Model

AgriShield models insured farms, seasonal policies, weather telemetry, automated claims, and API audit logs across five custom objects and a standard `Account` extension:

| Object / API Name | Purpose | Key Fields |
| :--- | :--- | :--- |
| **`Account`** *(Standard)* | Insured Farmer Profile | `Name`, `UPI_ID__c` |
| **`Land_Parcel__c`** | Geo-tagged Agricultural Plot | `Name`, `Farmer__c`, `Crop_Type__c`, `Acreage__c`, `District__c`, `Latitude__c`, `Longitude__c` |
| **`Insurance_Policy__c`** | Parametric Seasonal Coverage | `Land_Parcel__c`, `Farmer__c`, `Season__c`, `Start_Date__c`, `End_Date__c`, `Coverage_Amount__c`, `Premium_Amount__c`, `Status__c` |
| **`Weather_Log__c`** | Daily Meteorological Telemetry | `Land_Parcel__c`, `Log_Date__c`, `Max_Temperature__c`, `Rainfall_mm__c`, `Wind_Speed__c` |
| **`Payout_Claim__c`** | Auto-Generated Parametric Claim | `Insurance_Policy__c`, `Payout_Amount__c`, `Trigger_Reason__c`, `Status__c` (`Pending Approval`, `Approved`, `Processing`, `Disbursed`), `Transaction_Ref_ID__c`, `AI_Risk_Summary__c` |
| **`Integration_Log__c`** | Callout & Webhook Observability | Logs outbound Open-Meteo responses, status codes, and inbound webhook events |

---

## Core Modules & Technical Implementation

### 1. Weather Ingestion & Parametric Trigger Engine
* **`OpenMeteoService` & `DailyWeatherBatch`**: Scheduled batch Apex (`Database.Batchable`) that queries active insured `Land_Parcel__c` coordinates, executes HTTP `GET` callouts to the Open-Meteo API, inserts `Weather_Log__c` records, and logs telemetry to `Integration_Log__c`.
* **Automated Claim Trigger**: Evaluates incoming `Weather_Log__c` records against crop parametric thresholds (such as heatwaves exceeding `42.0°C`) and automatically generates `Payout_Claim__c` records with calculated payouts and breach descriptions.

### 2. Bi-Directional REST Payment Integration
* **`PayoutWebhookService` (`/services/apexrest/agrishield/v1/payout-webhook/*`)**:
  * **`GET /payout-webhook/{claimNumber}`**: Returns real-time claim status and payout details to external payment processors.
  * **`POST /payout-webhook/`**: Updates claim status to `Disbursed` and records `Transaction_Ref_ID__c` upon UPI settlement. Includes **idempotency protection** so duplicate webhook deliveries do not re-process already disbursed claims, plus structured `404` error handling.
* **`PayoutDisbursementAction`**: `@InvocableMethod` (`enqueueDisbursement`) that allows declarative Salesforce Flows to trigger asynchronous claim disbursements.

**Sample Inbound Webhook Payload (`POST`):**
```json
{
  "claimNumber": "CLM-0003",
  "status": "Disbursed",
  "transactionRefId": "UPI-9823749123"
}
```

### 3. LWC Operations Command Center & Dynamic Forms
* **`AgriShield Command Center` (`AgriShieldDashboardController`)**: Lightning Web Component console providing operations officers with live KPI metrics (active policies, pending claims, total disbursed volume), on-demand geo-coordinate weather checks (`checkLiveParcelWeather`), and one-click claim approvals (`approveClaim`).
* **Dynamic Forms on `Payout_Claim__c`**: Upgraded Lightning Record Page displaying contextual claim sections and the **`AI Risk Summary`** field.

### 4. Generative AI: Einstein Prompt Builder & Agentforce
* **Einstein Prompt Builder (`Generate Claim Risk Brief`)**:
  * Field-generation prompt template powered by **OpenAI GPT-4o mini** mapped to `Payout_Claim__c.AI_Risk_Summary__c`.
  * Synthesizes live record fields (`Trigger_Reason__c`, `Payout_Amount__c`, `Status__c`, crop details) into an underwriter-ready risk brief and agronomic recommendation.
* **Agentforce (`AgriShield Field Advisor`)**:
  * Built in **Agentforce Studio** with a dedicated **`Crop Insurance and Weather Risk`** subagent.
  * Backed by **`AgriShieldAgentActions`** (`public without sharing class` with `@InvocableMethod` `Get Farm Risk and Claim Briefing`), allowing officers or farmers to query by farmer name (e.g., *Suresh Verma*), land parcel (e.g., *Agra East Farm*), or claim number (e.g., *CLM-0003*) to receive active policy details, claim statuses, and live Open-Meteo weather conditions in a single conversational response.

---
## Live Demo & UI Walkthrough

### 1. AgriShield Parametric Operations Command Center (LWC + Flow)
Real-time KPI tracking, on-demand Open-Meteo geo-coordinate weather checks, one-click claim approvals, and farmer onboarding.
![AgriShield Command Center](screenshots/command-center-lwc.png)

### 2. In-App Agentforce Operations Advisor
Embedded Lightning Employee Agent providing conversational farm risk briefings, live Open-Meteo telemetry, and claim statuses directly inside the AgriShield app.
![Agentforce In-App Advisor](screenshots/agentforce-in-app-advisor.png)

### 3. Agentforce Studio Subagent Routing & Groundedness Trace
Multi-step reasoning trace routing to the `Crop Insurance and Weather Risk` subagent, invoking `AgriShieldAgentActions`, and passing output groundedness verification.
![Agentforce Studio Trace](screenshots/agentforce-studio-trace.png)

### 4. Einstein Prompt Builder — Automated Claim Risk Brief
GPT-4o mini field-generation prompt template synthesizing parametric breach thresholds and payout status into an underwriter brief on `Payout_Claim__c`.
![Prompt Builder Risk Summary](screenshots/prompt-builder-summary.png)

### 5. Parametric Data Model Views
<details>
<summary>Click to expand custom object records (Land Parcels, Policies, Weather Logs & Payout Claims)</summary>

| Geo-Tagged Land Parcels (`Land_Parcel__c`) | Active Seasonal Policies (`Insurance_Policy__c`) |
| :---: | :---: |
| ![Land Parcels](screenshots/data-land-parcels.png) | ![Insurance Policies](screenshots/data-insurance-policies.png) |

| Daily Weather Telemetry (`Weather_Log__c`) | Automated Payout Claims (`Payout_Claim__c`) |
| :---: | :---: |
| ![Weather Logs](screenshots/data-weather-logs.png) | ![Payout Claims](screenshots/data-payout-claims.png) |

</details>

---

## Project Structure

```text
agrishield-salesforce-agentforce/
├── force-app/
│   └── main/
│       └── default/
│           ├── applications/       # AgriShield Lightning App
│           ├── classes/            # Apex Services, Batch, REST, LWC Controller, Agent Actions & Test Suite
│           ├── flexipages/         # Dynamic Forms & Command Center App Page
│           ├── genAiFunctions/     # Agentforce Invocable Action Metadata
│           ├── genAiPlanners/      # Agentforce Reasoning Planner
│           ├── genAiPlugins/       # Crop Insurance and Weather Risk Subagent
│           ├── genAiPromptTemplates/ # Generate Claim Risk Brief (GPT-4o mini)
│           ├── lwc/                # AgriShield Command Center Lightning Web Components
│           ├── objects/            # Land_Parcel__c, Insurance_Policy__c, Weather_Log__c, Payout_Claim__c, Integration_Log__c
│           ├── permissionsets/     # AgriShield_Agent_Access (Einstein Agent User Permissions)
│           └── triggers/           # Weather_Log__c Parametric Breach Trigger
├── manifest/
│   └── package.xml                 # Full Metadata Retrieval & Deployment Manifest
└── README.md
```

---

## Setup & Deployment

### Prerequisites
* [Salesforce CLI (`sf`)](https://developer.salesforce.com/tools/salesforcecli)
* A Salesforce Developer Edition org with **Einstein Generative AI**, **Prompt Builder**, and **Agentforce** enabled

### 1. Clone & Authenticate
```bash
git clone [https://github.com/Abhay1804/agrishield-salesforce-agentforce.git](https://github.com/Abhay1804/agrishield-salesforce-agentforce.git)
cd agrishield-salesforce-agentforce
sf org login web --alias AgriShieldOrg --set-default
```

### 2. Deploy Metadata to Org
```bash
sf project deploy start --manifest manifest/package.xml
```

### 3. Post-Deployment Configuration
1. **Remote Site Settings / Named Credential**: Whitelist `https://api.open-meteo.com` in **Setup $\rightarrow$ Remote Site Settings** so `OpenMeteoService` can execute live weather callouts.
2. **Agent User Permissions**: Assign the **`AgriShield_Agent_Access`** Permission Set (granting Apex class access to `AgriShieldAgentActions` and `OpenMeteoService`, plus Read access on custom objects) to the **`AgriShield Field Advisor`** Einstein Agent User.
3. **Activate Prompt Template & Agent**:
   * Open **Setup $\rightarrow$ Prompt Builder** and confirm **`Generate Claim Risk Brief`** is **Active**.
   * Open **Setup $\rightarrow$ Agentforce Agents $\rightarrow$ AgriShield Field Advisor**, verify the **`Crop Insurance and Weather Risk`** subagent is linked to **`Get Farm Risk and Claim Briefing`**, and click **Activate**.

---

## Automated Testing & Verification

Run the test suite via Salesforce CLI or Developer Console:

```bash
sf apex run test --class-names AgriShieldTestSuite --result-format human --code-coverage --synchronous
```

**`AgriShieldTestSuite`** validates all 6 end-to-end execution paths:
1. **`testWeatherBreachTriggerAndLwcDashboard`**: Verifies extreme heat `Weather_Log__c` insertion auto-creates a `Payout_Claim__c`, updates LWC dashboard KPIs, and processes claim approval.
2. **`testDailyWeatherBatch`**: Tests `Database.executeBatch(new DailyWeatherBatch())` with `HttpCalloutMock` to confirm scheduled weather ingestion.
3. **`testLiveParcelWeatherCheck`**: Validates real-time LWC parcel weather checks against mocked Open-Meteo JSON payloads.
4. **`testOpenMeteoErrorHandling`**: Verifies graceful degradation (`isSuccess = false`) when Open-Meteo returns HTTP `503`.
5. **`testInboundRestWebhookAndIdempotency`**: Exercises `GET` status lookups, `POST` disbursement updates, duplicate webhook idempotency protection, and `404` responses.
6. **`testAgentforceActionAndInvocableDisbursement`**: Verifies `AgriShieldAgentActions.getFarmRiskBriefing` for both valid farm lookups and missing-record fallbacks alongside `PayoutDisbursementAction`.