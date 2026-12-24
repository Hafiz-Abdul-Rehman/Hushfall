import { createRoot } from 'react-dom/client'
import '@fontsource-variable/sour-gummy/index.css'
import './style.css'
import App from './App'

// the page always opens in winter, with the snowball
history.scrollRestoration = 'manual'
scrollTo(0, 0)

createRoot(document.getElementById('root')!).render(<App />)
