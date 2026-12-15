import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

import { hashPassword } from './auth.js';

const DEFAULT_DB = {
  version: 2,
  updatedAt: 0,
  admins: [],
  learners: {},
  payments: [],
  auditLogs: [],
  topics: [],
  lessons: [],
  items: [],
  videos: [],
  subscriptions: {},
};

export class ContentStore {
  constructor(rootDir) {
    this.rootDir = rootDir;
    this.dataDir = path.join(rootDir, 'data');
    this.uploadsDir = path.join(rootDir, 'uploads');
    this.dbPath = path.join(this.dataDir, 'db.json');

    fs.mkdirSync(this.dataDir, { recursive: true });
    for (const kind of ['video', 'audio', 'image']) {
      fs.mkdirSync(path.join(this.uploadsDir, kind), { recursive: true });
    }
    this.db = this._load();
  }

  _load() {
    if (!fs.existsSync(this.dbPath)) {
      const fresh = structuredClone(DEFAULT_DB);
      fresh.updatedAt = Date.now();
      this._save(fresh);
      return fresh;
    }
    try {
      const raw = JSON.parse(fs.readFileSync(this.dbPath, 'utf8'));
      return {
        ...structuredClone(DEFAULT_DB),
        ...raw,
        admins: raw.admins ?? [],
        learners: raw.learners ?? {},
        payments: raw.payments ?? [],
        auditLogs: raw.auditLogs ?? [],
        subscriptions: raw.subscriptions ?? {},
      };
    } catch {
      const fresh = structuredClone(DEFAULT_DB);
      fresh.updatedAt = Date.now();
      return fresh;
    }
  }

  _save(db = this.db) {
    db.updatedAt = Date.now();
    const tmp = `${this.dbPath}.tmp`;
    fs.writeFileSync(tmp, JSON.stringify(db, null, 2), 'utf8');
    fs.renameSync(tmp, this.dbPath);
  }

  saveMedia(kind, originalName, buffer) {
    if (!['video', 'audio', 'image'].includes(kind)) {
      throw new Error(`Unsupported media kind: ${kind}`);
    }
    const ext = path.extname(originalName || '').toLowerCase().replace(/[^a-z0-9.]/g, '') || _defaultExt(kind);
    const stem = path
      .basename(originalName || kind, path.extname(originalName || ''))
      .toLowerCase()
      .replace(/[^a-z0-9_-]+/g, '_')
      .replace(/^_+|_+$/g, '')
      .slice(0, 40) || kind;
    const id = crypto.randomBytes(4).toString('hex');
    const filename = `${stem}_${id}${ext}`;
    const relPath = `/uploads/${kind}/${filename}`;
    const fullPath = path.join(this.uploadsDir, kind, filename);
    fs.writeFileSync(fullPath, buffer);
    return {
      filename,
      relPath,
      fullPath,
      sizeBytes: buffer.length,
    };
  }

  resolveUploadPath(urlPath) {
    const clean = path.normalize(urlPath.replace(/^\/uploads\//, ''));
    if (clean.startsWith('..') || path.isAbsolute(clean)) return null;
    const full = path.join(this.uploadsDir, clean);
    if (!full.startsWith(this.uploadsDir)) return null;
    return full;
  }

  addTopic(topic) {
    const id = _slug(topic.id || topic.title);
    const record = {
      id,
      title: String(topic.title || '').trim(),
      subtitle: String(topic.subtitle || '').trim(),
      group: String(topic.group || 'everyday').trim(),
      color: String(topic.color || 'FF5B3FD9').replace(/^#/, '').toUpperCase(),
      icon: String(topic.icon || '').trim(),
      createdAt: Date.now(),
    };
    const idx = this.db.topics.findIndex((t) => t.id === id);
    if (idx >= 0) {
      this.db.topics[idx] = { ...this.db.topics[idx], ...record };
    } else {
      this.db.topics.push(record);
    }
    this._save();
    return record;
  }

  deleteTopic(id) {
    const before = this.db.topics.length;
    this.db.topics = this.db.topics.filter((t) => t.id !== id);
    this.db.lessons = this.db.lessons.filter((l) => l.topicId !== id);
    this.db.items = this.db.items.filter((i) => i.topic !== id);
    if (this.db.topics.length !== before) this._save();
    return this.db.topics.length !== before;
  }

  addLesson(payload) {
    const topicId = String(payload.topicId || '').trim();
    const title = String(payload.title || '').trim();
    if (!topicId || !title) {
      throw new Error('topicId and title are required');
    }
    const lessonId = payload.id ? _slug(payload.id) : `${topicId}_cms_${crypto.randomBytes(3).toString('hex')}`;
    const createdItems = [];
    const rawItems = Array.isArray(payload.items) ? payload.items : [];

    for (const raw of rawItems) {
      const english = String(raw.english || '').trim();
      if (!english) continue;
      const itemId = raw.id ? _slug(raw.id) : `${lessonId}_${crypto.randomBytes(3).toString('hex')}`;
      const item = {
        id: itemId,
        topic: topicId,
        type: ['letter', 'number', 'word', 'phrase', 'sentence'].includes(raw.type) ? raw.type : 'word',
        english,
        kirikeni: String(raw.kirikeni || '').trim(),
        audio: String(raw.audio || '').trim(),
        image: String(raw.image || '').trim(),
        sentences: Array.isArray(raw.sentences) ? raw.sentences.filter(Boolean) : [],
        altAudio: Array.isArray(raw.altAudio) ? raw.altAudio.filter(Boolean) : [],
        note: String(raw.note || '').trim(),
        createdAt: Date.now(),
      };
      this.db.items = this.db.items.filter((i) => i.id !== itemId);
      this.db.items.push(item);
      createdItems.push(item);
    }

    const lesson = {
      id: lessonId,
      topicId,
      title,
      description: String(payload.description || '').trim(),
      items: createdItems.map((i) => i.id),
      createdAt: Date.now(),
    };
    this.db.lessons = this.db.lessons.filter((l) => l.id !== lessonId);
    this.db.lessons.push(lesson);
    this._save();
    return { lesson, items: createdItems };
  }

  deleteLesson(id) {
    const target = this.db.lessons.find((l) => l.id === id);
    if (!target) return false;
    this.db.lessons = this.db.lessons.filter((l) => l.id !== id);
    const ids = new Set(target.items || []);
    this.db.items = this.db.items.filter((i) => !ids.has(i.id));
    this._save();
    return true;
  }

  addVideo(payload) {
    const title = String(payload.title || '').trim();
    const videoUrl = String(payload.videoUrl || '').trim();
    const youtubeId = String(payload.youtubeId || '').trim();
    if (!title || (!videoUrl && !youtubeId)) {
      throw new Error('title and either videoUrl or youtubeId are required');
    }
    const id = payload.id ? _slug(payload.id) : youtubeId || `vid_${crypto.randomBytes(4).toString('hex')}`;
    const record = {
      id,
      title,
      description: String(payload.description || '').trim(),
      topic: payload.topicId ? String(payload.topicId).trim() : null,
      videoUrl: videoUrl || null,
      thumbnail: payload.thumbnailUrl ? String(payload.thumbnailUrl).trim() : null,
      mimeType: payload.mimeType ? String(payload.mimeType) : null,
      sizeBytes: Number(payload.sizeBytes || 0),
      isUploaded: Boolean(videoUrl),
      createdAt: Date.now(),
    };
    this.db.videos = this.db.videos.filter((v) => v.id !== id);
    this.db.videos.unshift(record);
    this._save();
    return record;
  }

  deleteVideo(id) {
    const before = this.db.videos.length;
    this.db.videos = this.db.videos.filter((v) => v.id !== id);
    if (this.db.videos.length !== before) this._save();
    return this.db.videos.length !== before;
  }

  ensureDefaultAdmin(email, password) {
    if (this.db.admins.length > 0) return this.db.admins[0];
    return this.createAdmin({
      email,
      password,
      name: 'Super Admin',
      role: 'superadmin',
    });
  }

  findAdminByEmail(email) {
    const normalized = String(email || '').trim().toLowerCase();
    return this.db.admins.find((a) => a.email === normalized) || null;
  }

  findAdminById(id) {
    return this.db.admins.find((a) => a.id === id) || null;
  }

  listAdmins() {
    return this.db.admins.map(({ passwordHash, ...safe }) => safe);
  }

  createAdmin({ email, password, name = 'Admin', role = 'editor' }) {
    const normalized = String(email || '').trim().toLowerCase();
    if (!normalized || !normalized.includes('@')) {
      throw new Error('Valid email is required');
    }
    if (!password || String(password).length < 6) {
      throw new Error('Password must be at least 6 characters');
    }
    if (this.findAdminByEmail(normalized)) {
      throw new Error('An admin with this email already exists');
    }
    const admin = {
      id: `adm_${crypto.randomBytes(4).toString('hex')}`,
      email: normalized,
      name: String(name || 'Admin').trim(),
      role: role === 'superadmin' ? 'superadmin' : 'editor',
      passwordHash: hashPassword(password),
      createdAt: Date.now(),
    };
    this.db.admins.push(admin);
    this._save();
    const { passwordHash, ...safe } = admin;
    return safe;
  }

  updateAdminPassword(id, newPassword) {
    if (!newPassword || String(newPassword).length < 6) {
      throw new Error('New password must be at least 6 characters');
    }
    const admin = this.findAdminById(id);
    if (!admin) return false;
    admin.passwordHash = hashPassword(newPassword);
    this._save();
    return true;
  }

  deleteAdmin(id) {
    if (this.db.admins.length <= 1) {
      throw new Error('Cannot delete the last remaining admin account');
    }
    const before = this.db.admins.length;
    this.db.admins = this.db.admins.filter((a) => a.id !== id);
    if (this.db.admins.length !== before) this._save();
    return this.db.admins.length !== before;
  }

  logAudit({ actor = 'system', action, target = '', details = '' }) {
    const entry = {
      id: `log_${crypto.randomBytes(4).toString('hex')}`,
      actor: String(actor),
      action: String(action),
      target: String(target),
      details: String(details),
      createdAt: Date.now(),
    };
    this.db.auditLogs.unshift(entry);
    if (this.db.auditLogs.length > 500) {
      this.db.auditLogs.length = 500;
    }
    this._save();
    return entry;
  }

  upsertLearner(payload) {
    const uid = String(payload.uid || '').trim();
    if (!uid) throw new Error('uid is required');
    const existing = this.db.learners[uid];
    const now = Date.now();
    const record = {
      uid,
      email: String(payload.email ?? existing?.email ?? '').trim().toLowerCase(),
      name: String(payload.name ?? existing?.name ?? '').trim(),
      platform: String(payload.platform ?? existing?.platform ?? 'web').trim(),
      xp: Number(payload.xp ?? existing?.xp ?? 0),
      completedLessonsCount: Number(payload.completedLessonsCount ?? existing?.completedLessonsCount ?? 0),
      learnedWordsCount: Number(payload.learnedWordsCount ?? existing?.learnedWordsCount ?? 0),
      streak: Number(payload.streak ?? existing?.streak ?? 0),
      createdAt: existing?.createdAt ?? now,
      lastSeenAt: now,
    };
    this.db.learners[uid] = record;
    this._save();
    return record;
  }

  listLearners() {
    const now = Date.now();
    return Object.values(this.db.learners)
      .map((l) => {
        const sub = this.getSubscription(l.uid);
        const entitled = Boolean(sub.active && sub.plan !== 'free' && (!sub.expiresAt || sub.expiresAt > now));
        return {
          ...l,
          subscription: { ...sub, entitled },
        };
      })
      .sort((a, b) => (b.lastSeenAt || 0) - (a.lastSeenAt || 0));
  }

  findLearnerByEmail(email) {
    const norm = String(email || '').trim().toLowerCase();
    if (!norm) return null;
    return Object.values(this.db.learners).find((l) => l.email === norm) || null;
  }

  recordPayment(payload) {
    const ref = String(payload.reference || `REF-${Date.now()}`).trim();
    const existing = this.db.payments.find((p) => p.reference === ref);
    if (existing) return existing;

    const email = String(payload.email || '').trim().toLowerCase();
    let uid = String(payload.uid || '').trim();
    if (!uid && email) {
      const matched = this.findLearnerByEmail(email);
      uid = matched?.uid || `usr_${email.replace(/[^a-z0-9]/g, '_')}`;
    }

    const record = {
      id: `pay_${crypto.randomBytes(4).toString('hex')}`,
      reference: ref,
      uid,
      email,
      learnerName: String(payload.learnerName || '').trim(),
      amount: Number(payload.amount || 0),
      currency: String(payload.currency || 'NGN').toUpperCase(),
      plan: payload.plan === 'annual' ? 'annual' : 'monthly',
      provider: String(payload.provider || 'paystack').trim(),
      status: String(payload.status || 'succeeded').trim(),
      note: String(payload.note || '').trim(),
      createdAt: Number(payload.createdAt || Date.now()),
    };
    this.db.payments.unshift(record);
    if (record.uid) {
      this.upsertLearner({
        uid: record.uid,
        email: record.email,
        name: record.learnerName,
      });
    }
    this._save();
    return record;
  }

  listPayments() {
    return [...this.db.payments].sort((a, b) => (b.createdAt || 0) - (a.createdAt || 0));
  }

  getAnalytics() {
    const learners = this.listLearners();
    const now = Date.now();
    const weekAgo = now - 7 * 86400_000;
    const paidUsers = learners.filter((l) => l.subscription.entitled);
    const monthlyUsers = paidUsers.filter((l) => l.subscription.plan === 'monthly').length;
    const annualUsers = paidUsers.filter((l) => l.subscription.plan === 'annual').length;
    const activeLast7d = learners.filter((l) => (l.lastSeenAt || 0) >= weekAgo).length;

    let revenueNgn = 0;
    let revenueUsd = 0;
    let successfulPayments = 0;
    for (const p of this.db.payments) {
      if (p.status !== 'succeeded') continue;
      successfulPayments++;
      if (p.currency === 'NGN') revenueNgn += Number(p.amount || 0);
      if (p.currency === 'USD') revenueUsd += Number(p.amount || 0);
    }

    return {
      totalUsers: learners.length,
      paidUsers: paidUsers.length,
      freeUsers: Math.max(0, learners.length - paidUsers.length),
      monthlyUsers,
      annualUsers,
      activeLast7d,
      successfulPayments,
      revenueNgn,
      revenueUsd,
    };
  }

  setSubscription(uid, data) {
    this.db.subscriptions[uid] = {
      plan: data.plan || 'monthly',
      active: Boolean(data.active),
      expiresAt: data.expiresAt || null,
      provider: data.provider || 'paystack',
      willRenew: Boolean(data.willRenew),
      updatedAt: Date.now(),
    };
    this._save();
    return this.db.subscriptions[uid];
  }

  getSubscription(uid) {
    return (
      this.db.subscriptions[uid] || {
        plan: 'free',
        active: false,
        expiresAt: null,
        provider: 'none',
        willRenew: false,
      }
    );
  }

  exportPublicFeed(baseUrl) {
    const abs = (u) => {
      if (!u) return '';
      if (u.startsWith('http://') || u.startsWith('https://')) return u;
      return `${baseUrl}${u.startsWith('/') ? '' : '/'}${u}`;
    };
    return {
      version: this.db.version,
      updatedAt: this.db.updatedAt,
      topics: this.db.topics.map((t) => ({ ...t, icon: abs(t.icon) })),
      lessons: this.db.lessons,
      items: this.db.items.map((i) => ({
        ...i,
        audio: abs(i.audio),
        image: abs(i.image),
        sentences: (i.sentences || []).map(abs),
        altAudio: (i.altAudio || []).map(abs),
      })),
      videos: this.db.videos.map((v) => ({
        ...v,
        videoUrl: v.videoUrl ? abs(v.videoUrl) : null,
        thumbnail: v.thumbnail ? abs(v.thumbnail) : null,
      })),
    };
  }
}

function _slug(input) {
  return (
    String(input || '')
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, '_')
      .replace(/^_+|_+$/g, '')
      .slice(0, 48) || `id_${crypto.randomBytes(3).toString('hex')}`
  );
}

function _defaultExt(kind) {
  if (kind === 'video') return '.mp4';
  if (kind === 'audio') return '.mp3';
  return '.jpg';
}
