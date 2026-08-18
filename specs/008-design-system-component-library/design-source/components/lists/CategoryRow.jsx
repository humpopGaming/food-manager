import React from 'react';

/** Category-list row: name + optional locked badge + drag grip. Locked ("Uncategorised") rows have no grip. */
export function CategoryRow({ label, locked = false }) {
  return (
    <div style={{ borderBottom: '1px solid var(--fm-border-subtle)', background: 'var(--fm-canvas)' }}>
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 12, padding: '15px 16px' }}>
        <span style={{ fontFamily: 'var(--fm-font-body)', fontSize: '15px', fontWeight: 600, color: 'var(--fm-text-primary)' }}>{label}</span>
        {locked ? (
          <span style={{ display: 'flex', alignItems: 'center', gap: 5, padding: '6px 10px', background: 'var(--fm-surface-locked)', border: '1px solid var(--fm-border)' }}>
            <svg width="12" height="12" viewBox="0 0 24 24" fill="none" stroke="var(--fm-text-faint)" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round"><rect x="4" y="11" width="16" height="10" rx="1.5" /><path d="M8 11V7a4 4 0 0 1 8 0v4" /></svg>
            <span style={{ fontSize: '10px', fontWeight: 700, letterSpacing: '0.8px', textTransform: 'uppercase', color: 'var(--fm-text-faint)' }}>Locked</span>
          </span>
        ) : (
          <svg width="18" height="18" viewBox="0 0 24 24" fill="var(--fm-text-disabled)"><circle cx="9" cy="6" r="1.6" /><circle cx="15" cy="6" r="1.6" /><circle cx="9" cy="12" r="1.6" /><circle cx="15" cy="12" r="1.6" /><circle cx="9" cy="18" r="1.6" /><circle cx="15" cy="18" r="1.6" /></svg>
        )}
      </div>
    </div>
  );
}
