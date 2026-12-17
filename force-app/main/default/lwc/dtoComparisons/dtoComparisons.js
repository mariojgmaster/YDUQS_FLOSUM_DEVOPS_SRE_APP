import {LightningElement} from 'lwc';
import hasDto from '@salesforce/customPermission/DTO_Operate';
export default class DtoComparisons extends LightningElement { get allowed(){return !!hasDto;} }
