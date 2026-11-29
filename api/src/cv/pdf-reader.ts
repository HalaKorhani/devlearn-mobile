import { BadRequestException, Injectable } from '@nestjs/common';
import { itemsToLines, TextItem } from '../web/cv/cvImport';

export const MAX_PDF_BYTES = 5 * 1024 * 1024;
const MAX_PAGES = 6;

/** Reads the text of a PDF, the same way the website does it in the browser. The file is never stored. */
@Injectable()
export class PdfReader {
  async read(file: Buffer): Promise<string> {
    // unpdf ships as an ES module only; Node 22+ can require it
    // eslint-disable-next-line @typescript-eslint/no-require-imports
    const { getDocumentProxy } = require('unpdf') as { getDocumentProxy: (data: Uint8Array) => Promise<any> };
    let doc;
    try {
      doc = await getDocumentProxy(new Uint8Array(file));
    } catch (e) {
      const password = e instanceof Error && e.name === 'PasswordException';
      throw new BadRequestException(password ? 'This PDF is password protected. Remove the password and try again.' : 'This file could not be read as a PDF.');
    }
    const pages: string[] = [];
    for (let n = 1; n <= Math.min(doc.numPages, MAX_PAGES); n++) {
      const content = await (await doc.getPage(n)).getTextContent();
      const items: TextItem[] = (content.items as any[]).flatMap((it) =>
        'str' in it && 'transform' in it ? [{ text: it.str, x: it.transform[4], y: it.transform[5], width: it.width }] : [],
      );
      pages.push(itemsToLines(items).join('\n'));
    }
    return pages.join('\n\n');
  }
}
