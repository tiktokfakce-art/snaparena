export async function uploadPhoto(file) {
  const cloud = import.meta.env.VITE_CLOUDINARY_CLOUD_NAME;
  const preset = import.meta.env.VITE_CLOUDINARY_UPLOAD_PRESET;
  if (!cloud || !preset || cloud.includes('YOUR_')) throw new Error('Cloudinary n’est pas encore configuré. Consulte CONFIGURATION.md.');
  if (!file?.type?.startsWith('image/')) throw new Error('Choisis un fichier image.');
  if (file.size > 10 * 1024 * 1024) throw new Error('Image trop volumineuse : maximum 10 Mo.');
  const body = new FormData();
  body.append('file', file);
  body.append('upload_preset', preset);
  const response = await fetch(`https://api.cloudinary.com/v1_1/${cloud}/image/upload`, { method: 'POST', body });
  const result = await response.json();
  if (!response.ok) throw new Error(result.error?.message || 'Échec de l’envoi de la photo.');
  return { url: result.secure_url, publicId: result.public_id };
}
