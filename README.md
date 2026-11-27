# Tulipa Room 🌷

Espaço acadêmico pessoal com biblioteca de arquivos, matérias, notas e médias, frequência, planejamento geral, calendário, mural acadêmico, notificações e instalação como PWA.

## Tecnologias
- React + Vite
- Supabase Auth, Database e Storage
- Vercel

## Configuração
Configure `VITE_SUPABASE_URL` e `VITE_SUPABASE_ANON_KEY` no ambiente de implantação. O esquema do banco está em `supabase/schema.sql`.

O acesso atual utiliza autenticação anônima do Supabase protegida por uma senha de entrada do espaço. Ative **Allow anonymous sign-ins** em Authentication → Sign In / Providers no Supabase para habilitar o login.
