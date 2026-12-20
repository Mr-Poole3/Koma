#ifndef Koma_Bridging_Header_h
#define Koma_Bridging_Header_h

#include <stdlib.h>
#include <libxml/HTMLparser.h>
#include <libxml/xpath.h>
#include <libxml/xpathInternals.h>

static inline void koma_xml_free(void *ptr) {
    if (ptr != NULL) {
        xmlFree(ptr);
    }
}

static inline htmlDocPtr koma_html_parse(const char *buffer, int size) {
    if (buffer == NULL || size <= 0) {
        return NULL;
    }
    int opts = HTML_PARSE_RECOVER | HTML_PARSE_NOERROR | HTML_PARSE_NOWARNING | HTML_PARSE_NONET;
    return htmlReadMemory(buffer, size, "", "UTF-8", opts);
}

static inline xmlXPathObjectPtr koma_xpath_eval(xmlDocPtr doc, xmlNodePtr contextNode, const char *expr) {
    if (doc == NULL || expr == NULL) {
        return NULL;
    }
    xmlXPathContextPtr ctx = xmlXPathNewContext(doc);
    if (ctx == NULL) {
        return NULL;
    }
    if (contextNode != NULL) {
        ctx->node = contextNode;
    }
    xmlXPathObjectPtr obj = xmlXPathEvalExpression((const xmlChar *)expr, ctx);
    xmlXPathFreeContext(ctx);
    return obj;
}

static inline xmlChar *koma_xml_get_prop(xmlNodePtr node, const char *name) {
    if (node == NULL || name == NULL) {
        return NULL;
    }
    return xmlGetProp(node, (const xmlChar *)name);
}

#endif /* Koma_Bridging_Header_h */
