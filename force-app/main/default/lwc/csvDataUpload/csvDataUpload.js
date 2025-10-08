import { LightningElement, track } from 'lwc';
import getObjectList from '@salesforce/apex/CSVDataUploadController.getObjectList';
import parseCSVAndCreateRecords from '@salesforce/apex/CSVDataUploadController.parseCSVAndCreateRecords';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

export default class CsvDataUpload extends LightningElement {
    acceptedFormats = ['.csv'];
    @track objectOptions = [];
    @track selectedObject = '';

    connectedCallback() {
        getObjectList().then(result => {
            this.objectOptions = result.map(obj => {
                const capitalizedLabel = obj.charAt(0).toUpperCase() + obj.slice(1);
                return { label: capitalizedLabel, value: obj };
            });
        });
    }

    handleObjectChange(event) {
        this.selectedObject = event.detail.value;
    }

    handleUploadFinished(event) {
        const uploadedFiles = event.detail.files;
        if (!this.selectedObject || uploadedFiles.length === 0) {
            this.showToast('Error', 'Please select an object and upload a file.', 'error');
            return;
        }

        const documentId = uploadedFiles[0].documentId;
        parseCSVAndCreateRecords({
            contentDocumentId: documentId,
            objectApiName: this.selectedObject
        })
        .then(result => {
            const total = result.totalRecords || 0;
            const success = result.successCount || 0;
            const fail = result.failCount || 0;

            this.showToast(
                'Upload Successful',
                `Total Records: ${total}, Inserted: ${success}, Failed: ${fail}`,
                fail > 0 ? 'warning' : 'success'
            );
        })

        .catch(error => {
            this.showToast('Error ', error.body.message, 'error');
        });
    }

    showToast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
