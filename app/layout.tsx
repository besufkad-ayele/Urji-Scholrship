import './globals.css';
import type { Metadata } from 'next';
export const metadata: Metadata = { title: 'Urji Scholarships — Your China journey, made clear', description: 'Scholarship guidance for Ethiopian students applying to study in China.' };
export default function RootLayout({children}:{children:React.ReactNode}) { return <html lang="en"><body>{children}</body></html>; }
