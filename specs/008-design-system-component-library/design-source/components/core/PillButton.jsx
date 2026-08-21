import React from 'react';

/** Round action button used for the add-item/add-category/add-list bar and hero CTAs. */
export function PillButton({ variant = 'filled', icon, label, disabled = false, onClick, size = 48 }) {
  const bg = variant === 'filled' ? (disabled ? 'var(--fm-green-muted)' : 'var(--fm-green)')
    : variant === 'yellow' ? 'var(--fm-yellow)'
    : 'transparent';
  const color = variant === 'outline' ? 'var(--fm-text-primary)' : '#181a20';
  return (
    <button
      onClick={onClick}
      disabled={disabled}
      style={{
        height: `${size}px`,
        minWidth: label ? '56px' : `${size + 8}px`,
        padding: label ? '0 20px' : 0,
        borderRadius: 'var(--fm-radius-pill)',
        border: variant === 'outline' ? '1px solid var(--fm-border)' : 'none',
        background: bg,
        color,
        display: 'flex',
        alignItems: 'center',
        justifyContent: 'center',
        gap: '8px',
        fontFamily: 'var(--fm-font-body)',
        fontSize: '15px',
        fontWeight: 700,
        cursor: disabled ? 'default' : 'pointer',
        flexShrink: 0,
      }}
    >
      {icon}
      {label}
    </button>
  );
}
