'use client';
import {useEffect,useState} from 'react';
export function useDemoStore<T>(key:string,initial:T){const[value,setValue]=useState<T>(initial),[ready,setReady]=useState(false);useEffect(()=>{try{const saved=localStorage.getItem(key);if(saved)setValue(JSON.parse(saved) as T)}catch{}setReady(true)},[key]);useEffect(()=>{if(ready){try{localStorage.setItem(key,JSON.stringify(value))}catch{}}},[key,ready,value]);return [value,setValue] as const}
