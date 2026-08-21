import React from 'react';

/** Bottom-of-screen toast. "undo" variant is solid green with a draining countdown bar; "info" is a dark card, no bar. */
export function Toast({ kind = 'info', text, action }) {
  const isUndo = kind === 'undo';
  return (
    <div style={{ background: isUndo ? 'var(--fm-green)' : 'var(--fm-surface-card)', border: isUndo ? 'none' : '1px solid var(--fm-border)', overflow: 'hidden' }}>
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', padding: '13px 16px' }}>
        <span style={{ fontFamily: 'var(--fm-font-body)', fontSize: '14px', fontWeight: 600, color: isUndo ? '#181a20' : 'var(--fm-text-primary)' }}>{text}</span>
        {action ? <span style={{ fontFamily: 'var(--fm-font-body)', fontSize: '14px', fontWeight: 700, color: isUndo ? '#181a20' : 'var(--fm-green)' }}>{action}</span> : null}
      </div>
      {isUndo ? (
        <div style={{ height: 3, background: 'rgba(24,26,32,0.25)' }}>
          <div style={{ height: '100%', width: '40%', background: '#181a20' }} />
        </div>
      ) : null}
    </div>
  );
}
