import { LightningElement, wire, track } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { subscribe, unsubscribe, onError } from 'lightning/empApi';

import getDashboardData from '@salesforce/apex/AgriShieldDashboardController.getDashboardData';
import approveClaim from '@salesforce/apex/AgriShieldDashboardController.approveClaim';
import checkLiveParcelWeather from '@salesforce/apex/AgriShieldDashboardController.checkLiveParcelWeather';

const COLUMNS = [
    { label: 'Claim #', fieldName: 'claimNumber', type: 'text', initialWidth: 110 },
    { label: 'Farmer', fieldName: 'farmerName', type: 'text' },
    { label: 'Land Parcel', fieldName: 'parcelName', type: 'text' },
    { label: 'Policy', fieldName: 'policyNumber', type: 'text', initialWidth: 110 },
    { label: 'Trigger Reason', fieldName: 'triggerReason', type: 'text' },
    { label: 'Payout Amount', fieldName: 'payoutAmount', type: 'currency', initialWidth: 140 },
    { label: 'Status', fieldName: 'status', type: 'text', initialWidth: 145 },
    { label: 'Txn Ref ID', fieldName: 'transactionRefId', type: 'text' },
    {
        type: 'button',
        initialWidth: 130,
        typeAttributes: {
            label: 'Approve',
            name: 'approve_claim',
            variant: 'brand',
            disabled: { fieldName: 'disableApprove' }
        }
    }
];

export default class AgriShieldCommandCenter extends LightningElement {
    columns = COLUMNS;
    wiredResult;

    activePoliciesCount = 0;
    totalCoverage = 0;
    pendingClaimsCount = 0;
    disbursedAmount = 0;
    @track claims = [];
    @track parcelOptions = [];

    selectedParcelId = '';
    liveWeather;
    isCheckingWeather = false;

    // Platform Event Subscription state
    channelName = '/event/Payout_Alert__e';
    subscription = {};
    streamStatusLabel = 'Connecting Live Stream...';
    latestAlert;

    @wire(getDashboardData)
    wiredDashboard(result) {
        this.wiredResult = result;
        if (result.data) {
            const d = result.data;
            this.activePoliciesCount = d.activePoliciesCount || 0;
            this.totalCoverage = d.totalCoverage || 0;
            this.pendingClaimsCount = d.pendingClaimsCount || 0;
            this.disbursedAmount = d.disbursedAmount || 0;
            this.parcelOptions = d.parcels || [];
            this.claims = (d.claims || []).map(row => ({
                ...row,
                disableApprove: !row.isPending
            }));
        } else if (result.error) {
            this.showToast('Error loading dashboard', this.extractError(result.error), 'error');
        }
    }

    connectedCallback() {
        this.registerErrorListener();
        this.handleSubscribe();
    }

    disconnectedCallback() {
        if (this.subscription && this.subscription.channel) {
            unsubscribe(this.subscription, () => {});
        }
    }

    handleSubscribe() {
        const messageCallback = (response) => {
            const payload = response.data.payload;
            this.latestAlert = {
                claimNumber: payload.Claim_Number__c,
                payoutAmount: payload.Payout_Amount__c,
                status: payload.Status__c,
                message: payload.Message__c
            };
            this.showToast(
                `Payout Alert: ${payload.Claim_Number__c}`,
                payload.Message__c,
                'success'
            );
            refreshApex(this.wiredResult);
        };

        subscribe(this.channelName, -1, messageCallback).then((response) => {
            this.subscription = response;
            this.streamStatusLabel = 'Live Event Stream Active';
        });
    }

    registerErrorListener() {
        onError((error) => {
            this.streamStatusLabel = 'Event Stream Disconnected';
            console.error('EMP API error: ', JSON.stringify(error));
        });
    }

    dismissAlert() {
        this.latestAlert = null;
    }

    handleRefresh() {
        refreshApex(this.wiredResult);
    }

    handleParcelChange(event) {
        this.selectedParcelId = event.detail.value;
    }

    async handleCheckWeather() {
        if (!this.selectedParcelId) {
            this.showToast('Select a Farm', 'Please choose a Land Parcel first.', 'warning');
            return;
        }
        this.isCheckingWeather = true;
        try {
            const res = await checkLiveParcelWeather({ parcelId: this.selectedParcelId });
            if (res && res.isSuccess) {
                this.liveWeather = res;
            } else {
                this.showToast('Weather API Error', res ? res.errorMessage : 'Unable to fetch weather.', 'error');
            }
        } catch (err) {
            this.showToast('Error', this.extractError(err), 'error');
        } finally {
            this.isCheckingWeather = false;
        }
    }

    async handleRowAction(event) {
        const actionName = event.detail.action.name;
        const row = event.detail.row;

        if (actionName === 'approve_claim') {
            try {
                const msg = await approveClaim({ claimId: row.id });
                this.showToast('Claim Approved', msg, 'success');
                await refreshApex(this.wiredResult);
            } catch (err) {
                this.showToast('Approval Failed', this.extractError(err), 'error');
            }
        }
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }

    extractError(error) {
        if (error && error.body && error.body.message) {
            return error.body.message;
        }
        return 'An unexpected error occurred.';
    }
}