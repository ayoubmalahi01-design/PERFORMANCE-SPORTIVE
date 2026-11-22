// Real Office Open XML exporters.
// .xlsx and .docx are genuine ZIP packages with the required OOXML parts,
// not renamed text or Base64 blobs. JSZip writes the container.

import JSZip from 'jszip'

const XLSX_MIME = 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
const DOCX_MIME = 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'
const PDF_MIME = 'application/pdf'

const PDF_PAGE_WIDTH = 595.28
const PDF_PAGE_HEIGHT = 841.89

function escapeXml(value) {
  return String(value === null || value === undefined ? '' : value)
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;')
    .replace(/'/g, '&apos;')
    // Strip control characters that are illegal in XML 1.0.
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F]/g, '')
}

function colLetter(index) {
  let n = index + 1
  let out = ''
  while (n > 0) {
    const rem = (n - 1) % 26
    out = String.fromCharCode(65 + rem) + out
    n = Math.floor((n - 1) / 26)
  }
  return out
}

function sanitizeSheetName(name, fallback) {
  const cleaned = String(name || fallback).replace(/[\\/?*[\]:]/g, ' ').trim().slice(0, 31)
  return cleaned || fallback
}

function isArabic(text) {
  return /[\u0600-\u06FF]/.test(String(text || ''))
}

// ---------------------------------------------------------------------------
// XLSX
// ---------------------------------------------------------------------------

/**
 * @param {Array<{name:string, rows:Array<Array<any>>, headerRows?:number, titleRows?:number, widths?:number[], rtl?:boolean}>} sheets
 * @returns {Promise<Uint8Array>}
 */
export async function buildXlsx(sheets) {
  const list = Array.isArray(sheets) && sheets.length ? sheets : [{ name: 'Sheet1', rows: [] }]
  const zip = new JSZip()

  const contentTypes = [
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">',
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>',
    '<Default Extension="xml" ContentType="application/xml"/>',
    '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>',
    '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>',
    '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>',
    '<Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>'
  ]
  list.forEach((_, i) => {
    contentTypes.push(`<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>`)
  })
  contentTypes.push('</Types>')
  zip.file('[Content_Types].xml', contentTypes.join(''))

  zip.file('_rels/.rels', [
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">',
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>',
    '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>',
    '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/>',
    '</Relationships>'
  ].join(''))

  const workbookSheets = list.map((sheet, i) =>
    `<sheet name="${escapeXml(sanitizeSheetName(sheet.name, `Sheet${i + 1}`))}" sheetId="${i + 1}" r:id="rId${i + 1}"/>`
  ).join('')

  zip.file('xl/workbook.xml', [
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
    '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">',
    '<sheets>',
    workbookSheets,
    '</sheets>',
    '</workbook>'
  ].join(''))

  const rels = list.map((_, i) =>
    `<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>`
  ).join('')
  zip.file('xl/_rels/workbook.xml.rels', [
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">',
    rels,
    `<Relationship Id="rId${list.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>`,
    '</Relationships>'
  ].join(''))

  zip.file('xl/styles.xml', [
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
    '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">',
    '<fonts count="3">',
    '<font><sz val="11"/><name val="Calibri"/></font>',
    '<font><b/><sz val="11"/><name val="Calibri"/></font>',
    '<font><b/><sz val="14"/><name val="Calibri"/></font>',
    '</fonts>',
    '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>',
    '<borders count="2"><border><left/><right/><top/><bottom/><diagonal/></border><border><left style="thin"/><right style="thin"/><top style="thin"/><bottom style="thin"/><diagonal/></border></borders>',
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>',
    '<cellXfs count="5">',
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>',
    '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"><alignment vertical="center" wrapText="1"/></xf>',
    '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"><alignment vertical="center"/></xf>',
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0" applyAlignment="1"><alignment vertical="top" wrapText="1"/></xf>',
    '<xf numFmtId="0" fontId="1" fillId="0" borderId="1" xfId="0" applyFont="1" applyBorder="1"><alignment vertical="center" wrapText="1"/></xf>',
    '</cellXfs>',
    '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>',
    '</styleSheet>'
  ].join(''))

  zip.file('docProps/core.xml', [
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
    '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">',
    '<dc:title>Performance Sportive</dc:title>',
    '<dc:creator>Performance Sportive</dc:creator>',
    `<dcterms:created xsi:type="dcterms:W3CDTF">${new Date().toISOString()}</dcterms:created>`,
    '</cp:coreProperties>'
  ].join(''))

  zip.file('docProps/app.xml', [
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
    '<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties" xmlns:vt="http://schemas.openxmlformats.org/officeDocument/2006/docPropsVTypes">',
    '<Application>Performance Sportive</Application>',
    '</Properties>'
  ].join(''))

  list.forEach((sheet, index) => {
    const rows = sheet.rows || []
    const headerRows = sheet.headerRows || 0
    const titleRows = sheet.titleRows || 0
    const widths = sheet.widths || []
    const maxCols = rows.reduce((max, row) => Math.max(max, row.length), 1)

    const colsXml = widths.length
      ? `<cols>${widths.map((w, i) => `<col min="${i + 1}" max="${i + 1}" width="${Number(w) || 14}" customWidth="1"/>`).join('')}</cols>`
      : ''

    const sheetData = rows.map((row, r) => {
      const cells = row.map((cell, c) => {
        if (cell === null || cell === undefined || cell === '') {
          return `<c r="${colLetter(c)}${r + 1}"/>`
        }
        const style = r < titleRows ? 2 : r < titleRows + headerRows ? 4 : (typeof cell === 'string' && cell.length > 60 ? 3 : 0)
        if (typeof cell === 'number' && Number.isFinite(cell)) {
          return `<c r="${colLetter(c)}${r + 1}"${style ? ` s="${style}"` : ''}><v>${cell}</v></c>`
        }
        return `<c r="${colLetter(c)}${r + 1}" t="inlineStr"${style ? ` s="${style}"` : ''}><is><t xml:space="preserve">${escapeXml(cell)}</t></is></c>`
      }).join('')
      return `<row r="${r + 1}">${cells}</row>`
    }).join('')

    const lastRow = Math.max(rows.length, 1)
    const dimension = `A1:${colLetter(Math.max(maxCols - 1, 0))}${lastRow}`
    const view = `<sheetViews><sheetView workbookViewId="0"${sheet.rtl ? ' rightToLeft="1"' : ''}/></sheetViews>`

    zip.file(`xl/worksheets/sheet${index + 1}.xml`, [
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
      '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">',
      `<dimension ref="${dimension}"/>`,
      view,
      '<sheetFormatPr defaultRowHeight="15"/>',
      colsXml,
      `<sheetData>${sheetData}</sheetData>`,
      '</worksheet>'
    ].join(''))
  })

  return zip.generateAsync({ type: 'uint8array', compression: 'DEFLATE', mimeType: XLSX_MIME })
}

// ---------------------------------------------------------------------------
// DOCX
// ---------------------------------------------------------------------------

function runXml(text, { bold = false, size = 22, color = null } = {}) {
  const arabic = isArabic(text)
  const rPr = [
    bold ? '<w:b/>' : '',
    `<w:sz w:val="${size}"/><w:szCs w:val="${size}"/>`,
    arabic ? '<w:rtl/>' : '',
    color ? `<w:color w:val="${color}"/>` : ''
  ].join('')
  return `<w:r><w:rPr>${rPr}</w:rPr><w:t xml:space="preserve">${escapeXml(text)}</w:t></w:r>`
}

function paragraphXml(text, { style = null, bold = false, size = 22, align = null, bidi = false } = {}) {
  const arabic = isArabic(text) || bidi
  const pPr = [
    style ? `<w:pStyle w:val="${style}"/>` : '',
    arabic ? '<w:bidi/>' : '',
    align ? `<w:jc w:val="${align}"/>` : (arabic ? '<w:jc w:val="right"/>' : ''),
    '<w:spacing w:after="100" w:line="276" w:lineRule="auto"/>'
  ].join('')
  return `<w:p><w:pPr>${pPr}</w:pPr>${text === '' ? '' : runXml(text, { bold, size })}</w:p>`
}

function tableXml(block) {
  const headers = block.headers || []
  const rows = block.rows || []
  const cols = Math.max(headers.length, ...rows.map(r => r.length), 1)
  const width = Math.floor(9000 / cols)
  const grid = Array.from({ length: cols }, () => `<w:gridCol w:w="${width}"/>`).join('')
  const headerRow = headers.length
    ? `<w:tr>${headers.map(h => `<w:tc><w:tcPr><w:tcW w:w="${width}" w:type="dxa"/><w:shd w:val="clear" w:fill="E8EFEA"/></w:tcPr>${paragraphXml(String(h), { bold: true, bidi: true })}</w:tc>`).join('')}</w:tr>`
    : ''
  const bodyRows = rows.map(row => {
    const cells = []
    for (let i = 0; i < cols; i++) {
      const value = row[i]
      cells.push(`<w:tc><w:tcPr><w:tcW w:w="${width}" w:type="dxa"/></w:tcPr>${paragraphXml(value === null || value === undefined ? '' : String(value), { bidi: true })}</w:tc>`)
    }
    return `<w:tr>${cells.join('')}</w:tr>`
  }).join('')
  return `<w:tbl><w:tblPr><w:tblStyle w:val="TableGrid"/><w:tblW w:w="0" w:type="auto"/><w:bidiVisual/><w:tblLook w:val="04A0"/></w:tblPr><w:tblGrid>${grid}</w:tblGrid>${headerRow}${bodyRows}</w:tbl>`
}

/**
 * @param {{title:string, subtitle?:string, blocks:Array<object>, rtl?:boolean}} doc
 * @returns {Promise<Uint8Array>}
 */
export async function buildDocx(doc) {
  const zip = new JSZip()
  const blocks = doc.blocks || []

  const body = blocks.map(block => {
    if (!block) return ''
    if (block.type === 'heading') {
      return paragraphXml(block.text, { style: block.level === 2 ? 'Heading2' : 'Heading1', bold: true, size: block.level === 2 ? 26 : 30, bidi: true })
    }
    if (block.type === 'paragraph') {
      return paragraphXml(block.text, { size: 22, bidi: true })
    }
    if (block.type === 'small') {
      return paragraphXml(block.text, { size: 18, color: '666666', bidi: true })
    }
    if (block.type === 'table') {
      return tableXml(block)
    }
    if (block.type === 'spacer') {
      return paragraphXml('', {})
    }
    return ''
  }).join('')

  const documentXml = [
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
    '<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">',
    '<w:body>',
    paragraphXml(doc.title || 'Performance Sportive', { style: 'Title', bold: true, size: 36, bidi: true }),
    doc.subtitle ? paragraphXml(doc.subtitle, { size: 20, color: '555555', bidi: true }) : '',
    body,
    '<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1134" w:right="1134" w:bottom="1134" w:left="1134" w:header="708" w:footer="708" w:gutter="0"/><w:bidi/><w:rtlGutter/></w:sectPr>',
    '</w:body></w:document>'
  ].join('')

  zip.file('[Content_Types].xml', [
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">',
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>',
    '<Default Extension="xml" ContentType="application/xml"/>',
    '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>',
    '<Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>',
    '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>',
    '<Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>',
    '</Types>'
  ].join(''))

  zip.file('_rels/.rels', [
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">',
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>',
    '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>',
    '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/>',
    '</Relationships>'
  ].join(''))

  zip.file('word/_rels/document.xml.rels', [
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">',
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>',
    '</Relationships>'
  ].join(''))

  zip.file('word/styles.xml', [
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
    '<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">',
    '<w:docDefaults><w:rPrDefault><w:rPr><w:rFonts w:ascii="Calibri" w:hAnsi="Calibri" w:cs="Arial"/><w:sz w:val="22"/><w:szCs w:val="22"/></w:rPr></w:rPrDefault><w:pPrDefault><w:pPr><w:spacing w:after="100" w:line="276" w:lineRule="auto"/></w:pPr></w:pPrDefault></w:docDefaults>',
    '<w:style w:type="paragraph" w:default="1" w:styleId="Normal"><w:name w:val="Normal"/></w:style>',
    '<w:style w:type="paragraph" w:styleId="Title"><w:name w:val="Title"/><w:basedOn w:val="Normal"/><w:rPr><w:b/><w:sz w:val="36"/><w:szCs w:val="36"/></w:rPr></w:style>',
    '<w:style w:type="paragraph" w:styleId="Heading1"><w:name w:val="heading 1"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:rPr><w:b/><w:sz w:val="30"/><w:szCs w:val="30"/></w:rPr></w:style>',
    '<w:style w:type="paragraph" w:styleId="Heading2"><w:name w:val="heading 2"/><w:basedOn w:val="Normal"/><w:next w:val="Normal"/><w:rPr><w:b/><w:sz w:val="26"/><w:szCs w:val="26"/></w:rPr></w:style>',
    '<w:style w:type="table" w:styleId="TableGrid"><w:name w:val="Table Grid"/><w:tblPr><w:tblBorders><w:top w:val="single" w:sz="4" w:space="0" w:color="BFBFBF"/><w:left w:val="single" w:sz="4" w:space="0" w:color="BFBFBF"/><w:bottom w:val="single" w:sz="4" w:space="0" w:color="BFBFBF"/><w:right w:val="single" w:sz="4" w:space="0" w:color="BFBFBF"/><w:insideH w:val="single" w:sz="4" w:space="0" w:color="BFBFBF"/><w:insideV w:val="single" w:sz="4" w:space="0" w:color="BFBFBF"/></w:tblBorders></w:tblPr></w:style>',
    '</w:styles>'
  ].join(''))

  zip.file('docProps/core.xml', [
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
    '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">',
    '<dc:title>Performance Sportive</dc:title>',
    '<dc:creator>Performance Sportive</dc:creator>',
    `<dcterms:created xsi:type="dcterms:W3CDTF">${new Date().toISOString()}</dcterms:created>`,
    '</cp:coreProperties>'
  ].join(''))

  zip.file('docProps/app.xml', [
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>',
    '<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties"><Application>Performance Sportive</Application></Properties>'
  ].join(''))

  zip.file('word/document.xml', documentXml)

  return zip.generateAsync({ type: 'uint8array', compression: 'DEFLATE', mimeType: DOCX_MIME })
}

// ---------------------------------------------------------------------------
// PDF (dependency-free image-XObject writer + browser canvas rasterisation)
// ---------------------------------------------------------------------------

function pdfTextString(text) {
  // PDF literal strings are UTF-16BE hex strings so Arabic metadata survives.
  const value = String(text === null || text === undefined ? '' : text)
  let hex = 'FEFF'
  for (let index = 0; index < value.length; index += 1) {
    hex += value.charCodeAt(index).toString(16).padStart(4, '0').toUpperCase()
  }
  return `<${hex}>`
}

function pdfImageBytes(page) {
  const source = page && page.jpeg ? page.jpeg : page && page.bytes ? page.bytes : page
  if (source instanceof Uint8Array) return source
  if (source && typeof source.byteLength === 'number') return new Uint8Array(source)
  throw new Error('PDF page must contain JPEG image bytes')
}

/**
 * Build a real PDF 1.4 document. Each supplied JPEG is embedded as a
 * DCTDecode image XObject drawn on its own A4 page. No library is required.
 *
 * @param {Array<{jpeg:Uint8Array, width?:number, height?:number}>} pages
 * @param {string} title
 * @returns {Uint8Array}
 */
export function buildPdf(pages, title = '') {
  const list = (Array.isArray(pages) ? pages : [pages]).filter(Boolean)
  if (list.length === 0) throw new Error('PDF requires at least one page')

  const encoder = new TextEncoder()
  const chunks = []
  let totalLength = 0
  const push = part => {
    const bytes = typeof part === 'string' ? encoder.encode(part) : part
    chunks.push(bytes)
    totalLength += bytes.length
  }
  const offsets = [0]
  const writeObject = (id, parts) => {
    offsets.push(totalLength)
    push(`${id} 0 obj\n`)
    for (const part of parts) push(part)
    push('\nendobj\n')
  }

  // Binary comment marks the file as binary and keeps readers off 7-bit paths.
  push(Uint8Array.from([0x25, 0x50, 0x44, 0x46, 0x2d, 0x31, 0x2e, 0x34, 0x0a, 0x25, 0xe2, 0xe3, 0xcf, 0xd3, 0x0a]))

  const count = list.length
  const kids = Array.from({ length: count }, (_, index) => `${3 + 2 * index} 0 R`).join(' ')
  writeObject(1, ['<< /Type /Catalog /Pages 2 0 R >>'])
  writeObject(2, [`<< /Type /Pages /Count ${count} /Kids [${kids}] >>`])

  const metrics = []
  list.forEach((page, index) => {
    const jpeg = pdfImageBytes(page)
    if (!jpeg.length) throw new Error('PDF page image is empty')
    const width = Math.max(1, Math.round(Number(page && page.width) || 1))
    const height = Math.max(1, Math.round(Number(page && page.height) || 1))
    metrics.push({ width, height })
    const pageId = 3 + 2 * index
    const imageId = 4 + 2 * index
    const pageDict = [
      '<< /Type /Page /Parent 2 0 R',
      `/MediaBox [0 0 ${PDF_PAGE_WIDTH} ${PDF_PAGE_HEIGHT}]`,
      '/Resources << /ProcSet [/PDF /ImageC] /XObject << /Im1 ' + imageId + ' 0 R >> >>',
      `/Contents ${3 + 2 * count + index} 0 R >>`
    ].join(' ')
    writeObject(pageId, [pageDict])
    const imageDict = [
      '<< /Type /XObject /Subtype /Image',
      `/Width ${width} /Height ${height}`,
      '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode',
      `/Length ${jpeg.length} >>\nstream\n`
    ].join(' ')
    writeObject(imageId, [imageDict, jpeg, '\nendstream'])
  })

  metrics.forEach((size, index) => {
    const contentId = 3 + 2 * count + index
    const scale = Math.min(PDF_PAGE_WIDTH / size.width, PDF_PAGE_HEIGHT / size.height)
    const drawWidth = size.width * scale
    const drawHeight = size.height * scale
    const x = (PDF_PAGE_WIDTH - drawWidth) / 2
    const y = (PDF_PAGE_HEIGHT - drawHeight) / 2
    const stream = `q\n${drawWidth.toFixed(2)} 0 0 ${drawHeight.toFixed(2)} ${x.toFixed(2)} ${y.toFixed(2)} cm\n/Im1 Do\nQ\n`
    const body = `<< /Length ${encoder.encode(stream).length} >>\nstream\n${stream}endstream`
    writeObject(contentId, [body])
  })

  const infoId = 3 + 3 * count
  writeObject(infoId, [
    `<< /Title ${pdfTextString(title)} /Producer ${pdfTextString('Performance Sportive')} >>`
  ])

  const xrefOffset = totalLength
  push(`xref\n0 ${infoId + 1}\n0000000000 65535 f \n`)
  for (let id = 1; id <= infoId; id += 1) {
    push(`${String(offsets[id]).padStart(10, '0')} 00000 n \n`)
  }
  push(`trailer\n<< /Size ${infoId + 1} /Root 1 0 R /Info ${infoId} 0 R >>\nstartxref\n${xrefOffset}\n%%EOF\n`)

  const output = new Uint8Array(totalLength)
  let cursor = 0
  for (const chunk of chunks) {
    output.set(chunk, cursor)
    cursor += chunk.length
  }
  return output
}

/**
 * Rasterise report blocks to JPEG pages with a browser canvas. Text direction
 * and alignment follow the report language so Arabic pages render RTL.
 * This step is browser-only; `buildPdf` itself is pure and Node-testable.
 */
export function renderPdfPages(blocks, options = {}) {
  if (typeof document === 'undefined' || typeof window === 'undefined') {
    throw new Error('PDF page rendering requires a browser canvas')
  }
  const rtl = options.rtl !== undefined ? options.rtl : options.lang === 'ar'
  const width = 1240
  const height = 1754
  const margin = 72
  const fontFamily = '"Noto Naskh Arabic", "Segoe UI", Tahoma, Arial, sans-serif'

  let canvas = document.createElement('canvas')
  canvas.width = width
  canvas.height = height
  let ctx = canvas.getContext('2d')
  if (!ctx) throw new Error('Could not create a 2D canvas for PDF rendering')
  const pages = []
  let y = margin

  const resetPage = () => {
    canvas = document.createElement('canvas')
    canvas.width = width
    canvas.height = height
    ctx = canvas.getContext('2d')
    y = margin
  }
  const snapshot = () => {
    const dataUrl = canvas.toDataURL('image/jpeg', 0.9)
    const base64 = String(dataUrl).split(',')[1] || ''
    const binary = atob(base64)
    const bytes = new Uint8Array(binary.length)
    for (let index = 0; index < binary.length; index += 1) {
      bytes[index] = binary.charCodeAt(index)
    }
    pages.push({ jpeg: bytes, width, height })
  }
  const ensureSpace = needed => {
    if (y + needed > height - margin) {
      snapshot()
      resetPage()
    }
  }
  const applyTextStyle = (size, bold, color) => {
    ctx.font = `${bold ? '700 ' : ''}${size}px ${fontFamily}`
    ctx.direction = rtl ? 'rtl' : 'ltr'
    ctx.textAlign = rtl ? 'right' : 'left'
    ctx.textBaseline = 'top'
    ctx.fillStyle = color
  }
  const wrapLines = (text, size, maxWidth) => {
    applyTextStyle(size, false, '#1b2a24')
    const words = String(text === null || text === undefined ? '' : text).split(/\s+/).filter(Boolean)
    if (words.length === 0) return ['']
    const lines = []
    let current = ''
    for (const word of words) {
      const candidate = current ? `${current} ${word}` : word
      if (!current || ctx.measureText(candidate).width <= maxWidth) current = candidate
      else {
        lines.push(current)
        current = word
      }
    }
    if (current) lines.push(current)
    return lines
  }
  const drawText = (text, { size = 20, bold = false, color = '#1b2a24' } = {}) => {
    const lineHeight = Math.round(size * 1.5)
    const maxWidth = width - margin * 2
    for (const line of wrapLines(text, size, maxWidth)) {
      ensureSpace(lineHeight + 4)
      applyTextStyle(size, bold, color)
      ctx.fillText(line, rtl ? width - margin : margin, y)
      y += lineHeight
    }
  }
  const drawTable = (headers = [], rows = []) => {
    const cols = Math.max(headers.length, ...rows.map(row => row.length), 1)
    const colWidth = (width - margin * 2) / cols
    const cellPad = 10
    const fontSize = 15
    const lineHeight = 22
    const drawRow = (cells, header) => {
      const wrapped = cells.map(cell => wrapLines(cell, fontSize, colWidth - cellPad * 2))
      const rowHeight = Math.max(...wrapped.map(lines => lines.length * lineHeight), lineHeight) + 10
      ensureSpace(rowHeight + 4)
      if (header) {
        ctx.fillStyle = '#e8efea'
        ctx.fillRect(margin, y, width - margin * 2, rowHeight)
      }
      wrapped.forEach((lines, column) => {
        applyTextStyle(fontSize, Boolean(header), '#1b2a24')
        lines.forEach((line, lineIndex) => {
          const x = rtl
            ? margin + (column + 1) * colWidth - cellPad
            : margin + column * colWidth + cellPad
          ctx.fillText(line, x, y + 5 + lineIndex * lineHeight)
        })
      })
      y += rowHeight
    }
    if (headers.length) drawRow(headers, true)
    for (const row of rows) drawRow(Array.isArray(row) ? row : [row], false)
    y += 10
  }

  for (const block of blocks || []) {
    if (!block) continue
    if (block.type === 'heading') {
      drawText(block.text, { size: block.level === 2 ? 26 : 30, bold: true, color: '#124b3a' })
    } else if (block.type === 'paragraph') {
      drawText(block.text, { size: 19 })
    } else if (block.type === 'small') {
      drawText(block.text, { size: 15, color: '#666666' })
    } else if (block.type === 'table') {
      drawTable(block.headers || [], block.rows || [])
    } else if (block.type === 'spacer') {
      y += 18
    }
  }
  snapshot()
  return pages
}

export async function downloadPdf(blocks, filename, options = {}) {
  const pages = renderPdfPages(blocks, options)
  const bytes = buildPdf(pages, options.title || '')
  return downloadBytes(bytes, filename, PDF_MIME)
}

// ---------------------------------------------------------------------------
// CSV & download
// ---------------------------------------------------------------------------

export function buildCsv(rows) {
  const esc = value => {
    const s = value === null || value === undefined ? '' : String(value)
    return /[",\n\r;]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s
  }
  return '\uFEFF' + (rows || []).map(row => row.map(esc).join(',')).join('\r\n')
}

export function downloadBytes(bytes, filename, mimeType) {
  if (typeof document === 'undefined' || typeof URL === 'undefined') return false
  const blob = new Blob([bytes], { type: mimeType })
  const url = URL.createObjectURL(blob)
  const anchor = document.createElement('a')
  anchor.href = url
  anchor.download = filename
  document.body.appendChild(anchor)
  anchor.click()
  document.body.removeChild(anchor)
  setTimeout(() => URL.revokeObjectURL(url), 1500)
  return true
}

export async function downloadXlsx(sheets, filename) {
  const bytes = await buildXlsx(sheets)
  return downloadBytes(bytes, filename, XLSX_MIME)
}

export async function downloadDocx(doc, filename) {
  const bytes = await buildDocx(doc)
  return downloadBytes(bytes, filename, DOCX_MIME)
}

export function downloadCsv(rows, filename) {
  const csv = buildCsv(rows)
  return downloadBytes(new TextEncoder().encode(csv), filename, 'text/csv;charset=utf-8')
}

export { XLSX_MIME, DOCX_MIME, PDF_MIME }
